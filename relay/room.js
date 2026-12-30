// The rules of a room, apart from Cloudflare so that they can be tested without it.
// `sockets` lists who is in the room as { role: "host" | "guest", paired: boolean }.

// Somebody joins. Returns which sockets to close, and which one to pair the new one with (-1 for
// nobody yet).
export function join(sockets, role) {
  const close = [];
  let pair = -1;
  sockets.forEach((socket, index) => {
    // A phone that comes back replaces its old connection. Its partner has to start afresh too,
    // because it was talking to the old one.
    if (socket.role === role || socket.paired) close.push(index);
    else pair = index;
  });
  return { close, pair };
}

// The socket at `index` leaves. Returns which others to close.
export function leave(sockets, index) {
  if (!sockets[index].paired) return [];
  return sockets.flatMap((socket, other) => (other !== index && socket.paired ? [other] : []));
}

// Where a message from the socket at `index` goes, or -1 for nowhere.
export function target(sockets, index) {
  if (!sockets[index].paired) return -1;
  return sockets.findIndex((socket, other) => other !== index && socket.paired);
}
