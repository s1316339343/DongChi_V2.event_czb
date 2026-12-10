import localUnitTest from './LocalUnit.test';
import constraintUnit from './ConstraintUnit.test';
import recommendUnit from './RecommendUnit.test';
import toolUnit from './ToolUnit.test';
import adversarialUnit from './AdversarialUnit.test';
import toolCallGateUnit from './ToolCallGateUnit.test';
import preferenceUnit from './PreferenceUnit.test';

export default function testsuite() {
  localUnitTest();
  constraintUnit();
  recommendUnit();
  toolUnit();
  adversarialUnit();
  toolCallGateUnit();
  preferenceUnit();
}