// Resolve personal ownership from the verified Supabase user on every tool call.
// The runner primary key is independent of the auth user ID.
export async function scopedActivities(supabase: any, columns: string) {
  const { data: auth, error: authError } = await supabase.auth.getUser();
  if (authError || !auth?.user?.id) {
    throw new Error('Authentication required.');
  }

  const { data: runner, error: runnerError } = await supabase
    .from('runners')
    .select('id')
    .eq('user_id', auth.user.id)
    .maybeSingle();

  if (runnerError || !runner?.id) {
    throw new Error('Personal runner access unavailable.');
  }

  // Wrap the PostgREST thenable so it is not executed before filters are applied.
  return { query: supabase.from('activities').select(columns).eq('runner_id', runner.id) };
}
