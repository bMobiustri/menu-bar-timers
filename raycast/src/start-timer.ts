import { LaunchProps, Toast, showHUD, showToast } from "@raycast/api";
import { timers } from "./timers";

export default async function StartTimer(props: LaunchProps<{ arguments: { text: string } }>) {
  try {
    await showHUD(await timers("add", props.arguments.text));
  } catch (error) {
    await showToast({ style: Toast.Style.Failure, title: (error as Error).message });
  }
}
