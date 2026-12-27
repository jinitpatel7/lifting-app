// Sends the welcome email. Only the database trigger calls this, with a shared secret.
// See supabase/migrations/20261227000000_welcome_email.sql and ACCOUNTS.md.
import nodemailer from 'npm:nodemailer@6.10.1'
import { timingSafeEqual } from 'node:crypto'
import { Buffer } from 'node:buffer'

const need = (name: string) => {
  const value = Deno.env.get(name)
  if (!value) throw new Error(`${name} is not set`)
  return value
}

const matches = (given: string, expected: string) => {
  const a = Buffer.from(given), b = Buffer.from(expected)
  return a.length === b.length && timingSafeEqual(a, b)
}

// Email apps drop setline:// links, so the button goes through the start-workout function.
const start = `${need('SUPABASE_URL')}/functions/v1/start-workout`

const text = `Welcome to Setline

Your account is verified.

Start a workout: ${start}
`

const html = `<div style="background:#101512;padding:32px 16px;font-family:-apple-system,Helvetica,Arial,sans-serif">
  <div style="max-width:440px;margin:0 auto;background:#171d1a;border:1px solid #2c3531;border-top:3px solid #6d3df2;padding:28px">
    <table role="presentation" cellpadding="0" cellspacing="0" style="margin:0 0 22px"><tr><td style="padding:0 2px 0 0;vertical-align:middle"><div style="width:5px;height:4px;background:#ffffff;border-radius:1px;font-size:0;line-height:0">&nbsp;</div></td><td style="padding:0 2px 0 0;vertical-align:middle"><div style="width:7px;height:13px;background:#4b3399;border-radius:2px;font-size:0;line-height:0">&nbsp;</div></td><td style="padding:0 2px 0 0;vertical-align:middle"><div style="width:7px;height:23px;background:#7c4dff;border-radius:2px;font-size:0;line-height:0">&nbsp;</div></td><td style="padding:0 2px 0 0;vertical-align:middle"><div style="width:7px;height:33px;background:#7c4dff;border-radius:2px;font-size:0;line-height:0">&nbsp;</div></td><td style="padding:0 2px 0 0;vertical-align:middle"><div style="width:7px;height:4px;background:#ffffff;border-radius:1px;font-size:0;line-height:0">&nbsp;</div></td><td style="padding:0 0 0 8px;vertical-align:middle;color:#a78bfa;font-size:15px;font-weight:600">Setline</td></tr></table>
    <h1 style="margin:0 0 12px;color:#ffffff;font-size:26px;line-height:1.2">Welcome to Setline</h1>
    <p style="margin:0 0 20px;color:#ffffff;font-size:16px;line-height:1.5">Your account is verified.</p>
    <a href="${start}" style="display:block;padding:15px 20px;background:#6d3df2;color:#ffffff;font-size:16px;font-weight:600;text-align:center;text-decoration:none">Start a workout</a>
  </div>
</div>`

Deno.serve(async (request) => {
  if (!matches(request.headers.get('x-welcome-secret') ?? '', need('WELCOME_SECRET'))) return new Response('Forbidden', { status: 403 })
  const { email } = await request.json().catch(() => ({}))
  if (typeof email !== 'string' || !email.includes('@')) return new Response('Missing email', { status: 400 })
  // Supabase functions cannot use port 587, so this uses 465.
  const user = need('SMTP_USER')
  const mail = nodemailer.createTransport({ host: need('SMTP_HOST'), port: 465, secure: true, auth: { user, pass: need('SMTP_PASS') } })
  try {
    // An address object keeps commas and line breaks from adding more recipients.
    await mail.sendMail({ from: { name: 'Setline', address: user }, to: { name: '', address: email }, subject: 'Welcome to Setline', text, html })
  } catch (error) {
    console.error('welcome email failed:', (error as Error).message)
    return new Response('Not sent', { status: 502 })
  }
  return new Response('Sent')
})
