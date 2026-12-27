# Account setup

Accounts are optional. Until you finish steps 1 to 3, the app works offline and says sign-in is not set up yet. Steps 4 and 5 each turn on one more way to sign in.

This repository is public. Only the project address and the **publishable** key go in the app. Never copy a `sb_secret_` or `service_role` key into it.

## 1. Create the project

1. Create a project at [supabase.com/dashboard](https://supabase.com/dashboard).
2. Open **SQL Editor**, paste all of [the migration](supabase/migrations/20261226000000_training_snapshots.sql), and run it once.

## 2. Connect the app

1. Copy `ios/Supabase.example.xcconfig` to `ios/Supabase.xcconfig`. Git ignores the copy.
2. Fill in the project address without `https://`, and the publishable key from **Project Settings → API Keys**.
3. Build again. If Xcode does not pick the values up, check that the **Setline** target uses `Setline.xcconfig` for Debug and Release (**Project → Info → Configurations**).

## 3. Email

1. In **Authentication → URL Configuration**, add this redirect URL: `setline://auth/callback**`
2. In **Authentication → Sign In / Providers → Email**, keep **Confirm email** on. It also stops people finding out who has an account. Set the minimum password length to 8 and the code length to 6.
3. Add your own email sender under **Authentication → Emails → SMTP Settings**. Free projects cannot change the email templates without one, and the built-in sender only delivers to members of your Supabase team, a few messages an hour.
4. In **Authentication → Emails**, change two templates to send a code instead of a link. The app asks for a code, so creating an account and resetting a password do not work until this is done:
   - Confirm signup: [confirmation.html](supabase/templates/confirmation.html)
   - Reset password: [recovery.html](supabase/templates/recovery.html)

Leave any setting that requires the current password for a password change off. Password reset cannot work with it.

### Welcome email

Optional. A person gets one email when their address is first confirmed. If it cannot be sent, signing up still works.

1. Deploy `supabase/functions/welcome-email` and `supabase/functions/start-workout` with **Verify JWT** off. The first checks its own shared secret. The second is the email's button: it opens the app on an iPhone and takes no input.
2. Give the welcome function these secrets: `SMTP_HOST`, `SMTP_USER`, `SMTP_PASS`, and a long random `WELCOME_SECRET`. It connects on port 465, because Supabase functions cannot use 587.
3. Run [the welcome email migration](supabase/migrations/20261227000000_welcome_email.sql) in the **SQL Editor**.
4. In **Vault**, add `welcome_email_url` with the function's address and `welcome_email_secret` with the same `WELCOME_SECRET`.

When you change the email sender, update it in both **SMTP Settings** and the function secrets.

## 4. Sign in with Apple

Needs a paid Apple Developer membership.

1. Choose a bundle ID you own and set `SETLINE_PHONE_BUNDLE_IDENTIFIER` at project level. Set your signing team.
2. Turn on **Sign in with Apple** for that App ID in the Apple Developer portal.
3. In `ios/Supabase.xcconfig`, remove the slashes before `CODE_SIGN_ENTITLEMENTS`.
4. In Supabase, enable the **Apple** provider and put the same bundle ID in **Client IDs**. The app signs in natively, so the secret key can stay empty.

## 5. Sign in with Google

1. In [Google Cloud](https://console.cloud.google.com/auth/clients), set up the consent screen and publish it.
2. Create an OAuth client of type **Web application**, even though this is an iPhone app. Google sends people to Supabase, and Supabase sends them to the app.
3. Add this authorized redirect URI: `https://your-project-ref.supabase.co/auth/v1/callback`
4. In Supabase, enable the **Google** provider and paste the client ID and secret there. The secret stays in Supabase.

## 6. Try it

On an iPhone: create an account, enter the emailed code, log a workout, and check that **Settings** shows a new saved time. Then sign in on a second device or simulator and check the workout arrives. Also try a password reset, Apple, Google, and **Delete account** with a test account.

## How saving works

- The iPhone keeps its own copy and works offline. It saves a few seconds after a change and when the app closes. An open workout is saved after it ends.
- Each account holds one saved copy. If the iPhone and the account both changed, the app asks which to keep, and keeps the other under **Replaced data**.
- One copy can be up to 20 MB. The sample history uses about 12 KB per workout, so that is roughly 1,600 workouts.
- Signing in on a new iPhone loads everything in the account: workouts, routines, schedule, programs, custom exercises, goals, profile, bodyweight and check-ins. An iPhone that already has its own training asks which to keep. Reminders and other notification settings are set per iPhone.
- Progress photos and links to them stay on the iPhone. Sample data is never saved to an account.

## Known limits

- Deleting an account removes it and its saved copy from Supabase. It does not revoke the Apple authorization, because that needs a private Apple key on a server. People can remove it in **iPhone Settings → Apple Account → Sign in with Apple**. Apple asks App Store apps to do this for them, so add a small server function before you submit the app.
- Supabase's own backups may keep deleted data for a while, depending on your plan.

## Checking the database rules

The checks run on [PGlite](https://pglite.dev), a local Postgres, with a stand-in for Supabase's sign-in tables. They never touch your project.

```sh
mkdir -p /tmp/setline-pglite && npm install --prefix /tmp/setline-pglite @electric-sql/pglite
PGLITE_DIR=/tmp/setline-pglite node supabase/tests.mjs
```
