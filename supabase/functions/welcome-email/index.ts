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

const text = `Welcome to Setline

Your account is verified.

Your workouts, routines and progress now save to your account. Sign in on a new iPhone and they load on their own.

Progress photos stay on your iPhone.
`

const html = `<div style="background:#101512;padding:32px 16px;font-family:-apple-system,Helvetica,Arial,sans-serif">
  <div style="max-width:440px;margin:0 auto;background:#171d1a;border:1px solid #2c3531;border-top:3px solid #6d3df2;padding:28px">
    <p style="margin:0 0 20px;color:#a78bfa;font-size:14px;font-weight:600">Setline</p>
    <h1 style="margin:0 0 12px;color:#ffffff;font-size:26px;line-height:1.2">Welcome to Setline</h1>
    <p style="margin:0 0 20px;color:#ffffff;font-size:16px">Your account is verified.</p>
    <p style="margin:0 0 12px;color:#b9c4be;font-size:15px;line-height:1.5">Your workouts, routines and progress now save to your account. Sign in on a new iPhone and they load on their own.</p>
    <p style="margin:0;color:#b9c4be;font-size:15px;line-height:1.5">Progress photos stay on your iPhone.</p>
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
