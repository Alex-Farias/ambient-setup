# desc: Node.js LTS com npm, pnpm, yarn, TypeScript e tsx
# aliases: javascript js typescript ts nodejs npm pnpm yarn
# hosts:
# check: node --version && npm --version && pnpm --version && tsc --version
V=$(curl -fsSL https://nodejs.org/dist/index.json | jq -r '[.[] | select(.lts != false)][0].version')
curl -fsSL "https://nodejs.org/dist/$V/node-$V-linux-$XARCH.tar.gz" | tar xz -C /usr/local --strip-components=1 \
  --exclude=CHANGELOG.md --exclude=LICENSE --exclude=README.md
npm install -g --no-fund --no-audit pnpm yarn typescript tsx
