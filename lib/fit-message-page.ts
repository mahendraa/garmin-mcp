export function pageOtherMessages<T extends { type: string }>(
  messages: T[], include: boolean, offset: number, limit: number,
) {
  const counts = new Map<string, number>();
  for (const message of messages) {
    counts.set(message.type, (counts.get(message.type) ?? 0) + 1);
  }
  const page = include ? messages.slice(offset, offset + limit) : [];
  return {
    other_message_counts: Object.fromEntries(counts),
    other_messages: page,
    other_messages_total: messages.length,
    next_other_offset: include && offset + page.length < messages.length
      ? offset + page.length : null,
  };
}
