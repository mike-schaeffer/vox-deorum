/**
 * Tests for the study researcher (src/strategist/direct/study.ts): a question runs detached, and its
 * answer opens one later turn and stays in the study log.
 */

import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { agentRegistry } from '../../../../src/agents/runtime/agent-registry.js';
import { createAgentTool } from '../../../../src/agents/tools/agent-tools.js';
import { studyModule, StudyResearcher } from '../../../../src/strategist/direct/study.js';
import { createFakeVoxContext, makeStrategistParameters, type FakeVoxContext } from '../../../helpers/fake-vox-context.js';
import { enableFileMode, openTempRecords, type TempRecords } from '../../knowledge/directions-fixtures.js';

const researcher = agentRegistry.get('study-researcher') as StudyResearcher;
const input = { Questions: ['Which units beat Composite Bowmen?'], Purpose: 'The next war' };
let temp: TempRecords;
let fake: FakeVoxContext;

beforeEach(() => {
  temp = openTempRecords();
  fake = enableFileMode(createFakeVoxContext(), temp.store, undefined, { game: 'write', shared: {} });
});

afterEach(() => temp.dispose());

/** What the study module adds to a turn. */
function report(turn: number) {
  return studyModule.report!(fake.asContext(), makeStrategistParameters({ turn }));
}

it('returns to the strategist before the study ends', async () => {
  fake.execute.mockReturnValue(new Promise(() => {}));
  const result = await createAgentTool(researcher as any, fake.asContext()).execute!(input, { toolCallId: '1', messages: [] } as any);
  expect(result).toBeDefined();
  expect(fake.execute).toHaveBeenCalledWith('study-researcher', input);
});

it('gives the researcher the questions and the directions to the files', async () => {
  const messages = await researcher.getInitialMessages(makeStrategistParameters({ turn: 7 }), input, fake.asContext());
  expect(messages.at(-1)!.content).toContain(input.Questions[0]);
  expect(messages[0].content).toContain('/workspace/reference');
});

it('shows each answer once and keeps it in the log', async () => {
  const parameters = makeStrategistParameters({ turn: 7 });
  await researcher.getOutput(parameters, input, 'Horsemen do.', fake.asContext());
  await researcher.getOutput(parameters, { ...input, Questions: ['What does Drama need?'] }, 'Writing.', fake.asContext());

  const shown = await report(8);
  expect(shown?.text).toContain('Horsemen do.');
  expect(shown?.text).toContain('Writing.');
  await researcher.getOutput(parameters, input, 'Came later.', fake.asContext());
  shown?.settle?.();
  const next = await report(9);
  expect(next?.text).toContain('Came later.');
  expect(next?.text).not.toContain('Horsemen do.');
  expect(Buffer.from(temp.store.readFile('game/study.md')!).toString('utf8')).toContain('Horsemen do.');
});

it('writes nothing after a reload has cancelled the run', async () => {
  const aborter = new AbortController();
  aborter.abort();
  Object.assign(fake, { activeRoot: { abortController: aborter } });
  await expect(researcher.getOutput(makeStrategistParameters(), input, 'Late.', fake.asContext())).rejects.toThrow();
  Object.assign(fake, { activeRoot: undefined });
  expect(await report(8)).toBeUndefined();
  vi.restoreAllMocks();
});
