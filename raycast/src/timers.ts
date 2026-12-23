import { execFile } from "node:child_process";
import { homedir } from "node:os";
import { promisify } from "node:util";

const APP = `${homedir()}/Applications/Timers.app/Contents/MacOS/Timers`;

/** Runs the Timers app's command line half and returns its confirmation. Throws with a message to show. */
export async function timers(...args: string[]): Promise<string> {
  let stdout: string;
  try {
    ({ stdout } = await promisify(execFile)(APP, args, { timeout: 15_000 }));
  } catch (error) {
    const failure = error as NodeJS.ErrnoException & { stdout?: string };
    if (failure.code === "ENOENT") throw new Error("Timers.app isn't in your Applications folder");
    if (!failure.stdout) throw new Error("Timers didn't respond");
    stdout = failure.stdout;
  }
  const reply = JSON.parse(stdout) as { message?: string; error?: string };
  if (reply.error) throw new Error(reply.error);
  return reply.message ?? "";
}
