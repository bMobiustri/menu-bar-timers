import { Toast, closeMainWindow, showToast } from "@raycast/api";
import { timers } from "./timers";

export default async function ManageTimers() {
  try {
    await closeMainWindow();
    await timers("manage");
  } catch (error) {
    await showToast({ style: Toast.Style.Failure, title: (error as Error).message });
  }
}
