import localUnitTest from './LocalUnit.test';
import constraintUnit from './ConstraintUnit.test';
import recommendUnit from './RecommendUnit.test';
import toolUnit from './ToolUnit.test';

export default function testsuite() {
  localUnitTest();
  constraintUnit();
  recommendUnit();
  toolUnit();
}