const supabaseUrl = process.env.SUPABASE_URL ?? process.env.NEXT_PUBLIC_SUPABASE_URL;

export function GET(request: Request) {
  if (!supabaseUrl) return Response.json({ error: 'Supabase URL is not configured.' }, { status: 500 });

  return Response.json({
    resource: `${new URL(request.url).origin}/api/mcp`,
    authorization_servers: [new URL('/auth/v1', supabaseUrl).toString().replace(/\/$/, '')],
    bearer_methods_supported: ['header'],
  }, {
    headers: { 'cache-control': 'public, max-age=300' },
  });
}
