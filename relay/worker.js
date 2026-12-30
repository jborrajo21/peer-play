// Passes messages between two phones that play PeerPlay online. It keeps nothing, and cannot read
// the messages: the phones encrypt them with a key that only they know.
import { DurableObject } from "cloudflare:workers";
import { join, leave, target } from "./room.js";

const largestMessage = 300 * 1024;

// Phones name their room and their part in it as the WebSocket protocol, which is not logged.
function visitor(request) {
  const name = request.headers.get("Sec-WebSocket-Protocol") ?? "";
  const match = /^peerplay\.([0-9a-f]{32})\.(host|guest)$/.exec(name);
  return match && { protocol: name, room: match[1], role: match[2] };
}

export default {
  async fetch(request, env) {
    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      return new Response("PeerPlay relay\n");
    }
    const { room } = visitor(request) ?? {};
    if (!room) return new Response("Unknown protocol\n", { status: 400 });
    return env.ROOMS.get(env.ROOMS.idFromName(room)).fetch(request);
  },
};

export class Room extends DurableObject {
  // Sockets that are closing still count as connected for a while, so they are marked.
  members() {
    const sockets = this.ctx.getWebSockets().filter((socket) => {
      const about = socket.deserializeAttachment();
      return about && !about.left && socket.readyState === WebSocket.OPEN;
    });
    return { sockets, about: sockets.map((socket) => socket.deserializeAttachment()) };
  }

  end(socket, code, reason) {
    socket.serializeAttachment({ ...socket.deserializeAttachment(), left: true });
    try {
      socket.close(code, reason);
    } catch {
      // It has closed already.
    }
  }

  async fetch(request) {
    const { role, protocol } = visitor(request);
    const { sockets, about } = this.members();
    const plan = join(about, role);
    for (const index of plan.close) this.end(sockets[index], 4000, "The other phone connected again");

    const { 0: client, 1: server } = new WebSocketPair();
    this.ctx.acceptWebSocket(server);
    const paired = plan.pair >= 0;
    server.serializeAttachment({ role, paired });
    if (paired) {
      const other = sockets[plan.pair];
      other.serializeAttachment({ ...about[plan.pair], paired });
      other.send("ready");
      server.send("ready");
    }
    const headers = { "Sec-WebSocket-Protocol": protocol };
    return new Response(null, { status: 101, webSocket: client, headers });
  }

  webSocketMessage(socket, message) {
    if (typeof message === "string") return;
    const { sockets, about } = this.members();
    const index = sockets.indexOf(socket);
    if (index < 0) return;
    if (message.byteLength > largestMessage) return this.leave(socket);
    const to = target(about, index);
    if (to >= 0) sockets[to].send(message);
  }

  webSocketClose(socket) {
    this.leave(socket);
  }

  webSocketError(socket) {
    this.leave(socket);
  }

  leave(socket) {
    const mine = socket.deserializeAttachment();
    if (!mine || mine.left) return;
    // It may be closing, so it is not among the open ones any more.
    const { sockets, about } = this.members();
    const others = sockets.filter((other) => other !== socket);
    const room = [mine, ...about.filter((_, index) => sockets[index] !== socket)];
    this.end(socket, 1000, "Left");
    for (const index of leave(room, 0)) this.end(others[index - 1], 4000, "The other phone left");
  }
}
