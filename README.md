# Biggz

Biggz is an offline iPhone-first training log for experienced lifters who plan their own workouts. The first launch offers sign-in, but an account is optional. Tap **Sample data** to explore a made-up lifter.

Open **Routines → Exercise Library** to search the built-in catalog, add custom exercises, or browse substitutions. Tap a region on the Today muscle map to identify its muscles and open a filtered library.

Open **Routines → Workouts → New routine** in personal mode to build a plan. Drag exercise rows to reorder them. The routine options contain **Edit routine**, **Duplicate routine**, and **Version history**. Use **Analytics → Sessions → Repeat workout** to start from a completed plan and reference its recorded results.

Schedule a saved routine from **Routines** and start it on **Today**, or choose **Start empty workout**. Use the workout bar to return to the active session from any tab. **Complete set** records the displayed values, and **Undo completion** returns the set to pending. **End early** saves completed results alongside skipped and unfinished rows.

The active logger fills the screen and shows one exercise and one set at a time. The progress track, set tabs, and arrows move between them. Every change is saved as you make it, so closing the app and coming back reopens the workout where you left it, rest timer included. The arrow at the top minimizes it. One suggested load and rep line appears per lift. For per-side prescriptions, **Log left and right** opens separate result fields.

New to Biggz? **Routines → Starter plans** has ready-made plans for two to six days a week, ordered by your setup answers, or choose **Build your own**. A plan’s workouts are ordinary routines you can edit or delete. **Exercise library** has 193 exercises, and you can add your own.

**Routines** opens on **Schedule**. Choose **Edit schedule** to set your week start, switch to a rolling seven-day view, assign weekdays, set a rotation, or build a program block. Mark each program week and assign the versions containing your targets. Use **Move session** or **Skip session** on the calendar. A rotation advances when you finish its session with recorded sets or explicitly skip it. A missed day holds your place.

Use **Readiness** for an optional daily check-in and **Recovery** on the Today muscle map to see when each muscle last had logged work.

**Analytics** has five views. **Overview** shows a tile for each statistic, from workouts a week to reps per set, over 1 month to all time with a line of best fit. It also has a muscle balance radar and a body map that replays each week. **Milestones** starts with the training year as month calendars, then goals, streaks, and records. **Lifts** shows every chart for one exercise at a time. **Body** tracks bodyweight and progress photos. **Sessions** is a calendar shaded by sets. Tap a day to edit, compare, repeat, or delete a workout, or to add one you missed.

A streak counts the days since a run of workouts began, rest days included. It ends when the gap between training days is longer than your weekly workout goal allows: five days at the default of three workouts a week.

**Dashboard** gathers your streak, workouts a week, the average workout score of the last seven days, a strength trend, weekly volume, averages, bodyweight, sets by body area, and the latest records. **Today** opens with what is left to do: the workout, bodyweight, and the check-in. Finished items move below the muscle map, and the week's workout count is at the bottom.

**Weekly recap** on Overview summarizes a training week and separates scheduled completions, incomplete logs, and unscheduled work.

Expand **Workout score** at finish or in Analytics to see the breakdown against the session’s saved working targets. **Settings → Workout score weights** defaults to 60 for prescribed work completed, 25 for targets met, and 15 for effort alignment. Those weights share 80 points, so finishing exactly what was planned scores 80. The last 20 come from beating the previous workout (8) and setting all-time bests (12). Available weights are normalized on each workout. Finishing an unplanned workout still shows the session summary.

Open **Calorie inputs** on a finished workout to choose an activity and enter its duration. A weigh-in on that workout’s date lets Biggz show estimated gross calories using the Adult Compendium. [Compendium activity table](https://pacompendium.com/conditioning-exercise/)

Weight and rep suggestions appear only in the active logger. **Review progression** opens the exercise rules, where a change can apply once or to the routine. Historical sessions and already scheduled versions retain their saved plans.

Log bodyweight from **Today**. In **Analytics → Body**, edit past readings, review the trailing seven-day average, or set an optional weekly target rate. **Analytics → Sessions** also offers weigh-in editing for the selected date.

Use **Add progress photos** after finishing a workout, or link photos from the selected date or workout in Analytics. **Compare progress photos** shows two dates side by side. The iPhone app uses Photos to select originals or save a new camera photo. Biggz keeps the device reference and a small copy on the iPhone, so linked photos show without access to your library. The copies stay out of accounts, backups and shared files, and are removed when you unlink the photo. Your personal iCloud Photos storage follows your own Photos sync settings. [Apple’s iCloud Photos documentation](https://support.apple.com/en-us/108782)

## Backups and sharing

Open **Settings → Your data → Export or restore**. **Use in another app** exports workouts and bodyweight as CSV in pounds or kilograms; the workout file follows the Strong app’s column layout. You can also export a versioned full backup, or a CSV with every recorded detail. Restore previews the file and replaces the local profile only after confirmation. Full backups restore in the client that created them. Routine files work across iPhone and browser, and equivalent imports keep a single copy. Use **Share routine** or **Share workout summary** to see what you are about to share.

Full backups and account saves have optional controls for notes, bodyweight, readiness, forecasts, and device-photo references. On iPhone, the profile from setup (name, sex, birth date, height, body fat, experience and main goal) stays out of backup files unless you include it; signing in to an account always saves it. Photo files are excluded. References are off by default and may need relinking on another device. The detailed CSV uses kilograms, seconds, and meters, with separate columns for different kinds of load and side-specific results. Exported files contain readable data, so choose a private location for personal backups.

## Accounts

The iPhone app can sign in with email, Apple, or Google through your own Supabase project, recover by email, and keep training data saved to the account. It works fully without one. [ACCOUNTS.md](ACCOUNTS.md) has the setup steps.

The browser preview has a separate self-hosted account service with manual backups under **Settings → Account storage**.

The account service runs with the preview on Node.js 22.15 or later. It listens on loopback and defaults to `.setline-data` for its SQLite database and backup encryption key. Set `SETLINE_DATA_DIR` to a private persistent directory for long-lived use. An optional `SETLINE_BACKUP_KEY` supplies a stable 32-byte key as 64 hexadecimal characters. Keep the key with secure server backups so saved records remain readable.

For access from another device, serve the loopback app through an HTTPS reverse proxy and set `SETLINE_PUBLIC_ORIGIN` to its public HTTPS origin. No hosted service ships with the workspace. The account service uses password sign-in and has no password recovery flow.

## Native workout convenience

Use **Settings → Workout reminders** on iPhone to enable weekday or rotating-routine reminders, set a local time, and request notification permission. Reminders use generic text and open the corresponding date in Today. Biggz uses one reminder per eligible date within the next 14 days and queues the next known date for each rotation. Starting, moving, skipping, or finishing a scheduled workout refreshes pending requests. Open Biggz periodically to refresh the window and review a rotation that has missed its last scheduled date. iPhone Focus, notification delivery settings, and the system’s scheduling policies apply. [Notification authorization](https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications) · [Calendar triggers](https://developer.apple.com/documentation/usernotifications/uncalendarnotificationtrigger)

`setline://workout/active` returns to the personal active workout, or opens Today if the workout has ended. Notification links open the corresponding personal schedule date. The browser preview provides the regular in-app workout bar.

### Companion targets

The iPhone app and WidgetKit extension use iOS 17 or later. The Apple Watch app uses watchOS 10 or later. The **Setline** scheme embeds both products. Use **SetlineWatch** to debug the watchOS app. Set the same signing team for all three targets. If the supplied bundle ID is unavailable to your team, set `SETLINE_PHONE_BUNDLE_IDENTIFIER` at project level. Both embedded targets and the Watch companion relationship derive their IDs from it. [Apple’s WatchConnectivity sample](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity) · [Xcode system requirements](https://developer.apple.com/xcode/system-requirements/)

- **Apple Watch** shows the active personal workout, its remaining and completed set counts, the next set, and up to 12 available upcoming sets. The next set can be adjusted and logged from the first screen, with rest controls, undo and **Later**. **All sets** opens any of them to edit actual values, or to do its exercise next. It also supports recording effort and individual sides, rest controls, and confirmed finish or end early. The watch saves one pending command before sending it. The phone acknowledges only after saving. Retries reuse the same command ID, and an outdated command requires review. A delayed set is timestamped when the phone accepts it. The system schedules background delivery, and reopening Biggz on Watch retries pending work. [WatchConnectivity](https://developer.apple.com/documentation/watchconnectivity/wcsession)
- **Always On** keeps Biggz on the Watch while a workout is active. The Watch runs a strength workout session, which pauses, resumes and ends with the workout. With the wrist down it shows the rest countdown or training time, the next set and sets left. Starting a workout on iPhone opens Biggz on the Watch. watchOS asks for permission to add workouts, but Biggz doesn’t read health data or save workouts to Health. watchOS itself may still count the session’s activity. If permission is refused, logging works as before. The session ends after two hours without news from the iPhone. A free Apple team can sign the HealthKit entitlement. [Workout sessions](https://developer.apple.com/documentation/healthkit/running-workout-sessions) · [Always On](https://developer.apple.com/documentation/watchos-apps/designing-your-app-for-the-always-on-state)
- **Lock Screen and Dynamic Island** show workout status and the rest timer. Steppers change the next set’s load and reps, and **Log set** saves it, during rest too. Smaller buttons undo the last set, add 15 seconds of rest, end it, and send the exercise to the end of the workout. They run through App Intents and work without unlocking the iPhone. Each tap names the set it was drawn for, and a second **Log set** within three seconds is ignored, so a repeated tap can’t log a different one. A blank load starts from the last time the exercise was done. Tapping elsewhere returns to the active logger. On the iPhone’s Always On display the controls give way to dim text, and the timer turns into **Rest done** at the deadline. Settings controls whether to show the Live Activity and has **Log sets from the Lock Screen**, on by default. Off removes names, values and set controls from the ActivityKit payload and leaves the rest timer. Biggz ends the activity when the workout closes. [Live Activity interactivity](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities) · [Activity authorization](https://developer.apple.com/documentation/activitykit/activityauthorizationinfo)

### Paired-device verification

Run `swift test` on a Mac. Build and run the **Setline** scheme on a physical iPhone and install Biggz on its paired Apple Watch. The following runtime checks remain pending.

1. Start a personal workout on iPhone and verify that the Watch shows the correct next set. Disconnect the devices, log a set on Watch, and reopen the Watch app while disconnected. Verify that the action is still pending. Reconnect and retry, then verify that the phone has exactly one recorded set and the Watch shows the next one. Repeat with a conflicting phone edit and verify that the phone’s updated data survives.
2. Finish on the Watch while the logger is open on iPhone. Verify that the iPhone opens the saved summary and the Watch clears the active workout. Start another workout, finish it on iPhone, and verify the Watch clears. Also reconnect a queued Watch finish after finishing on iPhone and verify one completion timestamp.
3. Start a workout with a distinctive name. Lock iPhone and, without unlocking, change the load and reps, log the set, end the rest, undo and move the exercise. Verify each change in the logger and on the Watch. Turn **Log sets from the Lock Screen** off and verify only generic status and the rest timer remain.
4. Verify extend, end rest, the return link, and removal on finish. Test pause and relaunch, Live Activities disabled in system settings, and a dismissed activity. Test reminder permission approval and denial separately if needed.
5. Start a workout on iPhone and verify that Biggz opens on the Watch and asks for Workouts permission once. Lower the wrist for several minutes and verify the dim workout view stays, its timer runs, and the rest tap arrives. Raise the wrist part way through editing a set and verify the same set and values return. Pause, resume, finish and discard from iPhone with the wrist down, and verify the workout icon leaves the watch face. Refuse the permission and verify logging still works. Start a workout in another app and verify Biggz lets go until **Keep on screen** is tapped. Check that Health gains no Biggz workout.

## Open the preview

Run `npm run dev` from this folder. The Node.js preview stores routines, workout plans, weights, and preferences in the browser and includes the separate sample mode. Photo linking uses a supported local file picker, such as Chrome’s on desktop. Camera capture uses the iPhone app. [Open the local preview](http://127.0.0.1:4173/)

On a Mac with Xcode 16 or later, open `ios/Setline.xcodeproj`, select the **Setline** scheme and an iPhone simulator, then run. The deployment target is iOS 17.

Run `npm test` for browser model and storage tests and `swift test` for the native data repository tests.

See the [project brief](PROJECT_BRIEF.md) for the stage scope, data conventions, verification, and remaining work.
