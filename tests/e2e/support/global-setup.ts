/** Before any test: the sweeper of what a dead run left behind (users e2e_*, nodes "E2E *"). */
import { sweepLeftovers } from './site';

export default function globalSetup(): void {
  sweepLeftovers();
}
