import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { ChatMessage, ChatRequestBody, ChatResponse, StreamChatResponse, DeltaListener, CONNECT_TIMEOUT_MS, READ_TIMEOUT_MS } from './AiTypes';
import { Logger } from './Logger';

/**
 * AiHttpClient — 与模型服务通信（E1 拆分的第三块）
 *
 * 只做三件事：发请求、读流、把整个响应体拼起来。它不理解业务、不认识菜品、不做校验，
 * 这样"网络问题"和"模型输出问题"在排查时不会混在一起。
 *
 * baseUrl 从哪里来：**由编排层注入**，不在这里读配置。
 * 早期版本里 HTTP 方法直接调 CloudAiService.getBaseUrl()，那是反向依赖（底层依赖配置层），
 * 拆模块时会把两个文件焊死在一起。现在改成注入一个 provider：
 * CloudAiService.init() 时调用 AiHttpClient.configure(() => CloudAiService.getBaseUrl())。
 */
export class AiHttpClient {
  private static provider: (() => Promise<string>) | null = null;

  /** 由编排层注入"如何取 baseUrl"（不要在 HTTP 层读配置） */
  static configure(provider: () => Promise<string>): void {
    AiHttpClient.provider = provider;
  }

  private static baseUrlProvider(): Promise<string> {
    const p = AiHttpClient.provider;
    if (p === null) {
      return Promise.reject(new Error('AiHttpClient 未配置 baseUrl provider'));
    }
    return p();
  }


  /**
   * 单轮流式对话（SSE）：把模型输出按增量回调给调用方，最后返回完整文本。
   *
   * 为什么值得单独实现一套：真正的流式把"首字延迟"从「整段生成完」降到「第一个 token」，
   * 用户看到的是模型在一步步写，而不是一个不知道要转多久的菊花灯。
   *
   * 关键实现点：
   * - requestInStream + on('dataReceive') 拿到的是原始 ArrayBuffer；
   * - TextDecoder 必须开 stream 模式：一个 UTF-8 汉字可能被拆进两个 chunk，否则必乱码；
   * - SSE 按行解析，`data:` 后面可能是 JSON，也可能是 `[DONE]`；
   * - 非 200 的响应体不是 SSE，单独收集后交给 friendlyError 翻译。
   */
  static callChatStream(
    apiKey: string,
    model: string,
    systemPrompt: string,
    userPrompt: string,
    maxTokens: number,
    temperature: number,
    onDelta: DeltaListener
  ): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      AiHttpClient.baseUrlProvider().then((baseUrl) => {
        const url = baseUrl + '/chat/completions';
        const httpRequest = http.createHttp();
        const messages: ChatMessage[] = [
          { role: 'system', content: systemPrompt },
          { role: 'user', content: userPrompt }
        ];
        const requestBody: ChatRequestBody = {
          model: model,
          messages: messages,
          temperature: temperature,
          max_tokens: maxTokens,
          stream: true
        };
        const bodyStr = JSON.stringify(requestBody);
        const decoder = util.TextDecoder.create('utf-8');
        const decodeOptions: util.DecodeToStringOptions = { stream: true };

        let full: string = '';
        let sseBuffer: string = '';
        let nonSseBody: string = '';
        let ended: boolean = false;
        let gotCode: number = 0;
        let codeKnown: boolean = false;
        let settled: boolean = false;

        const settle = (err: Error | null): void => {
          if (settled) {
            return;
          }
          settled = true;
          try {
            httpRequest.off('dataReceive');
            httpRequest.off('dataEnd');
            httpRequest.off('headersReceive');
          } catch (e) {
            // 取消订阅失败不影响主流程
          }
          httpRequest.destroy();
          if (err !== null) {
            reject(err);
          } else {
            resolve(full);
          }
        };

        const maybeSettle = (): void => {
          if (settled) {
            return;
          }
          if (codeKnown && gotCode !== 200) {
            const detail = nonSseBody.length > 0 ? nonSseBody : '流式响应失败';
            settle(new Error('HTTP ' + gotCode + '：' + detail));
            return;
          }
          if (!ended) {
            return;
          }
          if (full.length > 0) {
            settle(null);
            return;
          }
          // 部分网关会忽略 stream:true 直接返回整段 JSON，这里兼容掉，
          // 避免"服务端不支持流式"被误判成 AI 不可用
          const whole = AiHttpClient.tryWholeResponse(nonSseBody);
          if (whole !== null) {
            full = whole;
            onDelta(whole);
            settle(null);
            return;
          }
          if (nonSseBody.length > 0) {
            settle(new Error('HTTP 响应异常：' + nonSseBody));
          } else {
            settle(new Error('模型返回内容为空'));
          }
        };

        const handleSseLine = (line: string): void => {
          const trimmed = line.trim();
          if (trimmed.length === 0 || trimmed.indexOf('data:') !== 0) {
            return;
          }
          const payload = trimmed.substring(5).trim();
          if (payload.length === 0) {
            return;
          }
          if (payload === '[DONE]') {
            // 网关发完 [DONE] 不一定会立刻断开连接。不在这里结算的话，
            // Promise 会一直挂到 readTimeout（60s），UI 就卡在"AI 正在生成"。
            ended = true;
            maybeSettle();
            return;
          }
          try {
            const parsed = JSON.parse(payload) as StreamChatResponse;
            const choices = parsed.choices;
            if (choices === undefined || choices.length === 0) {
              return;
            }
            const delta = choices[0].delta;
            if (delta === undefined || delta.content === undefined || delta.content.length === 0) {
              return;
            }
            full += delta.content;
            onDelta(delta.content);
          } catch (e) {
            // 单行解析失败不应中断整条流
          }
        };

        const feed = (text: string): void => {
          if (full.length === 0 && text.indexOf('data:') < 0) {
            nonSseBody += text;
          }
          sseBuffer += text;
          let idx = sseBuffer.indexOf('\n');
          while (idx >= 0) {
            handleSseLine(sseBuffer.substring(0, idx));
            sseBuffer = sseBuffer.substring(idx + 1);
            idx = sseBuffer.indexOf('\n');
          }
        };

        httpRequest.on('headersReceive', () => {
          // 拿到响应即开始收数据，头部无需额外处理
        });
        httpRequest.on('dataReceive', (chunk: ArrayBuffer) => {
          if (settled) {
            return;   // 已结算（成功或降级）后不再向 UI 推送增量
          }
          try {
            const bytes: Uint8Array = new Uint8Array(chunk);
            feed(decoder.decodeToString(bytes, decodeOptions));
          } catch (e) {
            // 解码异常仅丢弃该分片
          }
        });
        httpRequest.on('dataEnd', () => {
          ended = true;
          maybeSettle();
        });

        httpRequest.requestInStream(
          url,
          {
            method: http.RequestMethod.POST,
            header: {
              'Content-Type': 'application/json',
              'Accept': 'text/event-stream',
              'Authorization': 'Bearer ' + apiKey
            },
            extraData: bodyStr,
            expectDataType: http.HttpDataType.STRING,
            connectTimeout: CONNECT_TIMEOUT_MS,
            readTimeout: READ_TIMEOUT_MS
          },
          (err: Error, code: number) => {
            if (err) {
              settle(new Error('网络请求失败：' + JSON.stringify(err)));
              return;
            }
            gotCode = code;
            codeKnown = true;
            maybeSettle();
          }
        );
      }).catch((e: Error) => {
        reject(e);
      });
    });
  }

  /** 兼容"服务端忽略 stream 参数、直接返回整段 JSON"的情况 */
  private static tryWholeResponse(body: string): string | null {
    if (body.length === 0) {
      return null;
    }
    try {
      const parsed = JSON.parse(body) as ChatResponse;
      const choices = parsed.choices;
      if (choices === undefined || choices.length === 0) {
        return null;
      }
      const message = choices[0].message;
      if (message === undefined || message.content === undefined) {
        return null;
      }
      return message.content;
    } catch (e) {
      return null;
    }
  }

  /** 单轮对话，返回模型文本内容 */
  static callChat(
    apiKey: string,
    model: string,
    systemPrompt: string,
    userPrompt: string,
    maxTokens: number,
    temperature: number = 0.3
  ): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      AiHttpClient.baseUrlProvider().then((baseUrl) => {
        const url = baseUrl + '/chat/completions';
        const httpRequest = http.createHttp();
        const messages: ChatMessage[] = [
          { role: 'system', content: systemPrompt },
          { role: 'user', content: userPrompt }
        ];
        const requestBody: ChatRequestBody = {
          model: model,
          messages: messages,
          temperature: temperature,
          max_tokens: maxTokens
        };
        const bodyStr = JSON.stringify(requestBody);

        httpRequest.request(
          url,
          {
            method: http.RequestMethod.POST,
            header: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ' + apiKey
            },
            extraData: bodyStr,
            expectDataType: http.HttpDataType.STRING,
            connectTimeout: CONNECT_TIMEOUT_MS,
            readTimeout: READ_TIMEOUT_MS
          },
          (err: Error, data: http.HttpResponse) => {
            if (err) {
              httpRequest.destroy();
              reject(new Error('网络请求失败：' + JSON.stringify(err)));
              return;
            }
            const code = data.responseCode;
            const body = typeof data.result === 'string' ? data.result : JSON.stringify(data.result);
            httpRequest.destroy();

            if (code !== 200) {
              // 尽量把服务端返回的错误信息透出来，便于定位
              let detail = body;
              try {
                const parsed = JSON.parse(body) as ChatResponse;
                if (parsed.error !== undefined && parsed.error.message !== undefined) {
                  detail = parsed.error.message;
                }
              } catch (e) {
                // 保持原始 body
              }
              reject(new Error('HTTP ' + code + '：' + detail));
              return;
            }

            try {
              const parsed = JSON.parse(body) as ChatResponse;
              const choices = parsed.choices;
              if (choices === undefined || choices.length === 0) {
                reject(new Error('模型返回内容为空'));
                return;
              }
              const message = choices[0].message;
              if (message === undefined || message.content === undefined) {
                reject(new Error('模型返回结构异常'));
                return;
              }
              resolve(message.content);
            } catch (e) {
              reject(new Error('响应解析失败：' + JSON.stringify(e)));
            }
          }
        );
      }).catch((e: Error) => {
        reject(e);
      });
    });
  }
}
