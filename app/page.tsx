export default function HomePage() {
  return (
    <main className="page">
      <section className="card">
        <h1>Garmin MCP</h1>
        <p>Read-only access to your Running Tracker Garmin data for run assessments in ChatGPT and Claude.</p>
        <p className="muted">Connect this server from your AI client at <code>/api/mcp</code>.</p>
      </section>
    </main>
  );
}
