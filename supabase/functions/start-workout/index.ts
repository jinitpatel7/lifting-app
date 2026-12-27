// The "Start a workout" button in the welcome email. Opens the app on an iPhone. Public, and takes no input.
Deno.serve((request) => {
  if (/iPhone|iPod/.test(request.headers.get('user-agent') ?? '')) {
    return new Response(null, { status: 302, headers: { Location: 'setline://workout/start', 'Cache-Control': 'no-store' } })
  }
  return new Response('Open this link on your iPhone to start a workout in Setline.', { headers: { 'Content-Type': 'text/plain; charset=utf-8', Vary: 'User-Agent' } })
})
