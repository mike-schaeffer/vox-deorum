/**
 * @module strategist/direct/study
 *
 * Study after the turn. The direct strategist acts first and hands questions that need reading to
 * the `study-researcher`, which runs detached and reads the game reference and the records while the
 * game goes on. Its answers wait in `game/study.json` until one of the next turns shows them, and
 * `game/study.md` keeps them all.
 */

import { z } from "zod";
import type { ModelMessage } from "ai";
import { VoxAgent } from "../../agents/runtime/vox-agent.js";
import type { VoxContext } from "../../agents/runtime/vox-context.js";
import { renderSystemPrompt } from "../../agents/prompts/prompt-files.js";
import { bashToolName } from "../../agents/tools/tool-names.js";
import { insertRecordsDirections } from "../../knowledge/directions.js";
import type { StrategistParameters } from "../strategy-parameters.js";
import type { DirectModule } from "./module.js";
import { commitNotes, readNote, readState } from "./notes.js";

const waitingPath = "game/study.json";
const logPath = "game/study.md";

/** Name of the researcher agent. */
export const studyAgentName = "study-researcher";

/** Name of the tool that hands questions to the researcher. */
export const studyToolName = `call-${studyAgentName}`;

/** The questions the strategist asks. */
export interface StudyInput {
  Questions: string[];
  Purpose: string;
}

/** Read the answers that no turn has shown yet. */
function waitingAnswers(context: VoxContext<StrategistParameters>): string[] {
  return (readState(context, waitingPath)?.answers as string[] | undefined) ?? [];
}

/** Lets the strategist ask the researcher, and shows new answers once. */
export const studyModule: DirectModule = {
  orderTools: [studyToolName],
  agents: [studyAgentName],
  needsNotes: true,
  async report(context, { turn }) {
    const answers = waitingAnswers(context);
    if (answers.length === 0) return undefined;
    return {
      text: ["# Answers to your study questions", ...answers, `All answers stay in \`/workspace/${logPath}\`.`].join("\n\n"),
      // An answer that arrived during the turn waits for the next one.
      settle: () => commitNotes(context, turn, { [waitingPath]: JSON.stringify({ answers: waitingAnswers(context).slice(answers.length) }) }),
    };
  },
};

/** Reads the reference and the records to answer the strategist's questions after its turn. */
export class StudyResearcher extends VoxAgent<StrategistParameters, StudyInput, string> {
  readonly name = studyAgentName;
  readonly description = "Answers the direct strategist's questions from the game reference and records, after its turn";
  public override modelSize = "small" as const;
  public override fireAndForget = true;
  /** The answer is plain text, so a step without a tool call ends the study. */
  public override toolChoice = "auto";
  public override maxSteps = 8;

  public override toolDescription = "Ask for study after your turn. A researcher reads the game reference (every unit, building, technology and policy with its numbers) and your records while the game goes on, and the answers open one of your next turns. Use it for questions that need reading, such as \"Which Classical units beat Composite Bowmen, and what do they need?\". For one item now, use `explain-item` instead.";
  public override handoffSchema = z.object({
    Questions: z.array(z.string().min(1)).min(1).max(3).describe("One to three concrete questions"),
    Purpose: z.string().describe("The decision the answers are for"),
  });

  /** Get the researcher's instructions. */
  public async getSystem(_parameters: StrategistParameters, _input: StudyInput, context: VoxContext<StrategistParameters>): Promise<string> {
    return renderSystemPrompt(context, "study-researcher", {});
  }

  /** The researcher reads files and nothing else. */
  public override getActiveTools(): string[] {
    return [bashToolName];
  }

  /** Pass the questions after the directions to the records. */
  public override async getInitialMessages(
    parameters: StrategistParameters, input: StudyInput, context: VoxContext<StrategistParameters>
  ): Promise<ModelMessage[]> {
    const messages: ModelMessage[] = [{
      role: "user",
      content: [
        `The player leads ${parameters.metadata?.YouAre?.Name ?? "its civilization"} and asked after turn ${parameters.turn}.`,
        `The answers are for this decision: ${input.Purpose}`,
        ...input.Questions.map((question, index) => `${index + 1}. ${question}`),
      ].join("\n"),
    }];
    insertRecordsDirections(messages, context);
    return messages;
  }

  /** Keep the answer for the strategist's next turn and in the study log. */
  public override async getOutput(
    parameters: StrategistParameters, input: StudyInput, finalText: string, context: VoxContext<StrategistParameters>
  ): Promise<string | undefined> {
    const answer = finalText.trim() || "The researcher found no answer. Ask again if it still matters.";
    const entry = [`## Asked on turn ${parameters.turn}`, ...input.Questions.map((question) => `- ${question}`), "", answer].join("\n");
    const log = readNote(context, logPath) || "# Study answers";
    commitNotes(context, parameters.turn, {
      [waitingPath]: JSON.stringify({ answers: [...waitingAnswers(context), entry] }, null, 1),
      [logPath]: `${log.trimEnd()}\n\n${entry}\n`,
    });
    return answer;
  }
}
