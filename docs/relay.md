# The relay for playing online

Two phones on the internet usually cannot reach each other directly. The relay is a small program on Cloudflare that both connect to, and that passes their messages on.

- **It cannot read them.** The phones encrypt everything with a key made from the 12 characters of the code. The relay learns only the name of a room, which is also made from the code, and like any server it sees the phones' internet addresses.
- **It stores nothing.** A room exists only while a phone is connected to it.
- **Anyone who knows the address can use it.** There is no limit on how often, so somebody could use up your free plan. Keep the address to yourself.
- **Cost:** it is made for Cloudflare's free plan. Check their current limits before many people use it.

## Setting it up

You need a free Cloudflare account and Node.js. In this folder's `relay/`:

```
cd relay
npx wrangler login     # opens the browser
npx wrangler deploy    # prints the address of the relay
```

Then add the address to `Config/Local.xcconfig`, without `https://`:

```
RELAY_HOST = peerplay-relay.<your name>.workers.dev
```

Build the app again and install it on both phones. Git ignores that file, so the address stays out of the public repository.

## Trying it without an account

`scripts/check-relay.sh` runs the relay on the Mac and tests it with the app's own connection code. Give it the address of a deployed relay to test that one instead. `scripts/validate.sh` does not do this, because it needs nothing but Xcode, so run it after every change in `relay/`.

## Changing it

`room.js` holds the rules and `worker.js` connects them to Cloudflare. The app's tests use a copy in Swift (`LocalRelay`), and a test checks that both follow the same rules.
