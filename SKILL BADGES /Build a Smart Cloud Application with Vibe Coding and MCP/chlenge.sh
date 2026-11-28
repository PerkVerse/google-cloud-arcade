# ===== SECTION 0: Enter your lab values =====
export PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
gcloud config set project "$PROJECT_ID"
read -p "Enter REGION (from lab panel, e.g. us-central1): " REGION
read -p "Enter ADK SERVICE NAME (from lab panel): " ADK_SERVICE
export REGION ADK_SERVICE
echo "Project: $PROJECT_ID | Region: $REGION | ADK: $ADK_SERVICE"

# ===== TASK 1: Download code =====
cd ~
gcloud storage cp gs://${PROJECT_ID}-labconfig-bucket/labs_code.zip .
unzip -o labs_code.zip

# Paste the .env block from your lab page here (cd ~/zoo_guide_agent, cat << 'EOF' > .env ... EOF)

cd ~/zoo_guide_agent
set -a; source .env; set +a
HOST=${MCP_SERVER_URL#https://}; HOST=${HOST%%/*}
MCP_SERVICE=${HOST%%.*}; MCP_SERVICE=${MCP_SERVICE%-$PROJECT_NUMBER}
echo "MCP service: $MCP_SERVICE"

# Enable the 5 APIs from Console > APIs & Services > Library:
# Agent Platform, Artifact Registry, Compute Engine, Cloud Build, Cloud Run Admin
# Then click "Check my progress"

# ===== TASK 2: Fix + test + deploy MCP server =====
cd ~/mcp-on-cloudrun
uv run --python 3.13 server.py
# Error: NameError: name 'mcp' is not defined -> press Ctrl+C, then fix:
agy
# In agy: Fix the error in server.py   (then /quit)
# Or manually: nano server.py and add under the imports:
#   mcp = FastMCP("Zoo Animal MCP Server")

# Run the server again
uv run --python 3.13 server.py
# Open a SECOND terminal tab and run:
cd ~/mcp-on-cloudrun
gcloud config set project "$PROJECT_ID"
uv run --python 3.13 local_mcp_call.py
# Click "Check my progress", then Ctrl+C the server in the first tab

# Deploy to Cloud Run
cd ~/mcp-on-cloudrun
gcloud run deploy "$MCP_SERVICE" \
    --no-allow-unauthenticated \
    --region="$REGION" \
    --source=. \
    --min=1 \
    --set-env-vars=FASTMCP_STATELESS_HTTP=true \
    --project="$PROJECT_ID" \
    --labels=lab-dev=mcp-zoo-cloud-run-service
# Click "Check my progress"

# ===== TASK 3: Connect agent to MCP =====
export AUDIENCE="https://${MCP_SERVICE}-${PROJECT_NUMBER}.${REGION}.run.app"
export ID_TOKEN=$(gcloud auth print-identity-token --audiences="$AUDIENCE")

mkdir -p ~/.gemini/config
cat << EOF > ~/.gemini/config/mcp_config.json
{
  "mcpServers": {
    "zoo-remote": {
      "serverUrl": "${AUDIENCE}/mcp/",
      "headers": {
        "Authorization": "Bearer $ID_TOKEN"
      }
    }
  }
}
EOF

agy
# Inside agy, run in order:
#   /mcp                          (zoo-remote should show a green tick, press ESC)
#   Where can I find penguins?    (choose "always allow")
#   /find --animal="lion"
#   /quit

gcloud run services logs read "$MCP_SERVICE" --region="$REGION" --limit=5
# Click "Check my progress"

# ===== TASK 4: ADK agent =====
cd ~/zoo_guide_agent
grep -n "TODO" agent.py
# Edit agent.py (nano agent.py or Cloud Shell Editor) and complete the TODOs:
# import google_search, add the MCP toolset with MCP_SERVER_URL + ID_TOKEN header,
# and attach both tools to the agent

gcloud config set project "$PROJECT_ID"
python -m venv .venv
source .venv/bin/activate
pip install --no-cache-dir -r requirements.txt

cd ~
adk web
# Open http://localhost:8000, select zoo_guide_agent, ask: Where can I find bears?
# Press Ctrl+C twice, then click "Check my progress"

# Deploy ADK agent to Cloud Run
cd ~/zoo_guide_agent
adk deploy cloud_run \
--project="$PROJECT_ID" \
--region="$REGION" \
--service_name="$ADK_SERVICE" \
--with_ui \
. \
-- \
--labels=lab-dev=cloud-zoo-run-adk-service \
--allow-unauthenticated
# Answer y if asked about unauthenticated invocations
# Click "Check my progress"

# Open the Service URL, select zoo_guide_agent, keep Token Streaming Off,
# ask: Where can I find elephants?
# Click "Check my progress"
