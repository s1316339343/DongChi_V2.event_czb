import localUnitTest from './LocalUnit.test';
import constraintUnit from './ConstraintUnit.test';
import recommendUnit from './RecommendUnit.test';

export default function testsuite() {
  localUnitTest();
  constraintUnit();
  recommendUnit();
}