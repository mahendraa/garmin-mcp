import type { Metadata } from 'next';
import './style.css';

export const metadata: Metadata = {
  title: 'Garmin MCP',
  description: 'Read-only Garmin run data for ChatGPT and Claude.',
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
