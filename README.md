# Timers

A menu bar app that runs timers and alarms to the second, and Raycast commands that start and manage them.

- `app/`: the Swift app. `app/build.sh` tests it, builds it, and installs `~/Applications/Timers.app`.
- `raycast/`: "Start Timer" and "Manage Timers". Run `npm install`, then `npm run dev` once to add them to Raycast.

Type a time, then an optional label: `5m "tea"`, `1h30 laundry`, `11:20 "call mom"`, `tomorrow 8am gym`.
With no am or pm, `11:20` means whichever comes first.

Each ring shows a notification. The sound repeats for up to two minutes and never plays while the Mac is muted.
Timers survive quitting the app or restarting. One that ends while the Mac is asleep rings when it wakes.
Saved timers are in `~/Library/Application Support/Timers/timers.json`.
