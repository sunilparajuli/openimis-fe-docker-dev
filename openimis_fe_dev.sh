#!/bin/bash

# --- Configuration ---
OPENIMIS_FE_JS_REPO="https://github.com/openimis/openimis-fe_js.git"
OPENIMIS_FE_INSUREE_JS_REPO="https://github.com/openimis/openimis-fe-insuree_js.git"
BRANCH="release/25.04"

# --- Clone Repositories into current directory ---
if [ ! -d "openimis-fe_js" ]; then
    echo "Cloning openimis-fe_js..."
    git clone --depth 1 -b "$BRANCH" "$OPENIMIS_FE_JS_REPO" openimis-fe_js
fi

if [ ! -d "openimis-fe-insuree_js" ]; then
    echo "Cloning openimis-fe-insuree_js..."
    git clone --depth 1 -b "$BRANCH" "$OPENIMIS_FE_INSUREE_JS_REPO" openimis-fe-insuree_js
fi

# --- Update openimis.json ---
echo "Updating openimis.json..."
node -e '
const fs = require("fs");
const file = "openimis-fe_js/openimis.json";
if (fs.existsSync(file)) {
  const data = JSON.parse(fs.readFileSync(file, "utf8"));
  data.modules.forEach(m => {
    if (m.name === "InsureeModule") {
      m.npm = "@openimis/fe-insuree@file:/modules/openimis-fe-insuree_js";
    } else if (m.npm && m.npm.includes(">=v")) {
      m.npm = m.npm.replace(">=v", "");
    }
  });
  fs.writeFileSync(file, JSON.stringify(data, null, 2), "utf8");
  console.log("Updated module versions to exact 25.04 values in openimis.json");
}
'

# --- Add missing dependency and update proxy in package.json ---
echo "Updating package.json..."
node -e '
const fs = require("fs");
const file = "openimis-fe_js/package.json";
if (fs.existsSync(file)) {
  const pkg = JSON.parse(fs.readFileSync(file, "utf8"));
  let updated = false;
  if (!pkg.dependencies["@sentry/react"]) {
    pkg.dependencies["@sentry/react"] = "^7.114.0";
    console.log("Added @sentry/react dependency to package.json");
    updated = true;
  }
  if (!pkg.dependencies["material-table"]) {
    pkg.dependencies["material-table"] = "1.69.1";
    console.log("Added material-table dependency to package.json");
    updated = true;
  }
  if (pkg.proxies && pkg.proxies.api) {
    pkg.proxies.api.target = "https://demo.openimis.org";
    console.log("Updated API proxy target to https://demo.openimis.org");
    updated = true;
  }
  if (pkg.proxy && pkg.proxy !== "https://demo.openimis.org") {
    pkg.proxy = "https://demo.openimis.org";
    console.log("Updated proxy to https://demo.openimis.org");
    updated = true;
  }
  if (updated) {
    fs.writeFileSync(file, JSON.stringify(pkg, null, 2), "utf8");
  }
}
'

# --- Create Dockerfile.dev (Node 22) ---
echo "Creating Dockerfile.dev..."
cat << 'EOF' > Dockerfile.dev
FROM node:22-bookworm
# Install global dependencies
RUN yarn global add serve
WORKDIR /app
EXPOSE 3000
EOF

# --- Create docker-compose.yml ---
echo "Creating docker-compose.yml..."
cat << 'EOF' > docker-compose.yml
version: '3.8'
services:
  frontend:
    build:
      context: .
      dockerfile: Dockerfile.dev
    volumes:
      - ./openimis-fe_js:/app
      - ./openimis-fe-insuree_js:/modules/openimis-fe-insuree_js
      - /app/node_modules
    ports:
      - "3000:3000"
    environment:
      - CHOKIDAR_USEPOLLING=true
      - WATCHPACK_POLLING=true
      - NODE_OPTIONS=--openssl-legacy-provider
    entrypoint: >
      /bin/bash -c "
        cd /app &&

        echo '--- 1. Loading Configuration to update package.json ---' &&
        # This command reads openimis.json and injects the 30+ modules into package.json
        yarn load-config openimis.json &&

        echo '--- 2. Preparing local Insuree module ---' &&
        cd /modules/openimis-fe-insuree_js && 
        yarn install && 
        yarn link &&
        (yarn start &) &&

        echo '--- 3. Installing all modules (Core + Plugins) ---' &&
        cd /app && 
        yarn install &&
        yarn link @openimis/fe-insuree &&

        echo '--- 4. Final Assembly Sync ---' &&
        yarn load-config openimis.json &&

        echo '--- 6. Starting Dev Server ---' &&
        yarn start
      "

  portainer:
    image: portainer/portainer-ce:latest
    container_name: portainer
    restart: always
    ports:
      - "9000:9000"
      - "9443:9443"
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock
      - portainer_data:/data

volumes:
  portainer_data:
EOF