cat > ~/solve.sh <<'EOS'
#!/bin/bash
export PATH=$PATH:$HOME/.local/bin
TRIES=10

C='\033[1;36m'; G='\033[1;32m'; R='\033[1;31m'; Y='\033[1;33m'; N='\033[0m'
step(){ printf "\n${C}▶ %s${N}\n" "$1"; }
ok(){ printf "  ${G}✔ %s${N}\n" "$1"; }
fail(){ printf "  ${R}✘ %s${N}\n" "$1"; }
retry(){
  local label="$1" pat="$2" i out rc; shift 2
  for i in $(seq 1 $TRIES); do
    out=$("$@" 2>&1 </dev/null); rc=$?
    if { [ -z "$pat" ] && [ $rc -eq 0 ]; } || { [ -n "$pat" ] && echo "$out" | grep -qiE "$pat"; }; then
      ok "$label"; LAST="$out"; return 0
    fi
    printf "  ${Y}↻ %s - retry %s/%s${N}\n" "$label" "$i" "$TRIES"; sleep 4
  done
  fail "$label"; echo "$out" | tail -6; return 1
}

clear
printf "${C}════════ GSP540 • ADK Challenge Lab • Auto Solver ════════${N}\n\n"

PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
printf "Project ID :- ${G}%s${N} (auto-detected)\n" "$PROJECT_ID"

MODEL=""
while [ -z "$MODEL" ]; do
  read -rp "Enter Model :- " MODEL </dev/tty
  MODEL=$(echo "$MODEL" | xargs)
done

BUCKET=""
while [ -z "$BUCKET" ]; do
  read -rp "Enter Bucket Name :- " BUCKET </dev/tty
  BUCKET=$(echo "$BUCKET" | xargs | sed 's#^gs://##; s#/*$##')
done
cd ~

step "Task 1 • Setup"
retry "Download lab code" "" bash -c "[ -f ~/adk_project.zip ] || gcloud storage cp gs://${BUCKET}/adk_project.zip ~/"
unzip -oq ~/adk_project.zip -d ~ && ok "Unzip project"
retry "Install ADK" "" pip install -q google-adk
cd ~/adk_project
retry "Install requirements" "" pip install -q -r requirements.txt
adk telemetry disable >/dev/null 2>&1
pkill -f "adk web" 2>/dev/null
for d in my_google_search_agent geo_validator llm_auditor; do
cat > $d/.env <<EOF
GOOGLE_GENAI_USE_ENTERPRISE=true
GOOGLE_GENAI_USE_VERTEXAI=true
GOOGLE_CLOUD_PROJECT=$PROJECT_ID
GOOGLE_CLOUD_LOCATION=global
MODEL=$MODEL
EOF
done
ok "Configured .env files"

step "Fixing agent code"
unzip -p ~/adk_project.zip '*my_google_search_agent/agent.py' > my_google_search_agent/agent.py
python3 - <<'PY'
import re
p="my_google_search_agent/agent.py"
s=open(p).read()
if "google_search" not in s:
    s="from google.adk.tools import google_search\n"+s
if not re.search(r'^\s*tools\s*=', s, re.M):
    s=re.sub(r'(\bAgent\(\s*\n)', r'\1    tools=[google_search],\n', s, count=1)
open(p,"w").write(s)
PY
python3 -m py_compile my_google_search_agent/agent.py && ok "Travel Scout -> google_search enabled"

cat > geo_validator/agent.py <<'PY'
import asyncio
from pydantic import BaseModel
from google.adk import Agent
from google.adk.runners import InMemoryRunner
from google.adk.sessions import Session
from google.genai import types
import os
from dotenv import load_dotenv
import sys
sys.path.append(os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))
from callback_logging import log_query_to_model, log_model_response
import google.cloud.logging

load_dotenv()
model_name = os.getenv("MODEL")
cloud_logging_client = google.cloud.logging.Client()
cloud_logging_client.setup_logging()

class CountryCapital(BaseModel):
    capital: str

async def main():
    app_name = 'geo_validator_app'
    user_id_1 = 'user1'
    root_agent = Agent(
        model=model_name,
        name="geo_validator",
        instruction="Answer questions about the capital city of a country.",
        output_schema=CountryCapital,
        disallow_transfer_to_parent=True,
        disallow_transfer_to_peers=True,
        before_model_callback=log_query_to_model,
        after_model_callback=log_model_response,
    )
    runner = InMemoryRunner(agent=root_agent, app_name=app_name)
    my_session = await runner.session_service.create_session(app_name=app_name, user_id=user_id_1)
    async def run_prompt(session: Session, new_message: str):
        content = types.Content(role='user', parts=[types.Part.from_text(text=new_message)])
        print('** User says:', content.model_dump(exclude_none=True))
        async for event in runner.run_async(user_id=user_id_1, session_id=session.id, new_message=content):
            if event.content and event.content.parts and event.content.parts[0].text:
                print(f'** {event.author}: {event.content.parts[0].text}')
        cloud_logging_client.close()
    await run_prompt(my_session, "What is the capital of France?")

if __name__ == "__main__":
    asyncio.run(main())
PY
python3 -m py_compile geo_validator/agent.py && ok "Destination Verifier -> JSON schema enforced"

unzip -p ~/adk_project.zip '*llm_auditor/agent.py' > llm_auditor/agent.py
python3 - <<'PY'
import re
p="llm_auditor/agent.py"
s=open(p).read()
s=re.sub(r'^(\s*)#\s*(from .*reviser.*)$', r'\1\2', s, flags=re.M)
if not re.search(r'sub_agents\s*=\s*\[[^\]]*reviser_agent', s):
    s=re.sub(r'sub_agents\s*=\s*\[\s*critic_agent\s*,?\s*\]', 'sub_agents=[critic_agent, reviser_agent]', s)
open(p,"w").write(s)
PY
python3 -m py_compile llm_auditor/agent.py && ok "Brochure Auditor -> reviser enabled"

step "Task 4 • Run geo_validator"
retry "geo_validator output" '"capital"' python3 geo_validator/agent.py
echo "$LAST" | grep -E '"capital"' | head -1 | sed 's/^/    /'

step "Task 3 • CLI chat"
t3(){ printf 'What is the currency exchange rate for Japan?\nexit\n' | adk run my_google_search_agent; }
retry "adk run (currency of Japan)" 'yen|JPY' t3

step "Task 2 and 5 • Web agents"
start_web(){
  pkill -f "adk web" 2>/dev/null; sleep 1
  nohup adk web --port 8000 --allow_origins "regex:https://.*\.cloudshell\.dev" >/tmp/adkweb.log 2>&1 </dev/null &
  for i in $(seq 1 40); do curl -s localhost:8000/list-apps >/dev/null && return 0; sleep 2; done; return 1
}
ask(){
  curl -s -m 150 -X POST localhost:8000/apps/$1/users/u1/sessions/$3 -H 'Content-Type: application/json' -d '{}' >/dev/null
  curl -s -m 150 -X POST localhost:8000/run -H 'Content-Type: application/json' \
   -d "{\"app_name\":\"$1\",\"user_id\":\"u1\",\"session_id\":\"$3\",\"new_message\":{\"role\":\"user\",\"parts\":[{\"text\":\"$2\"}]}}"
}
t2(){ ask my_google_search_agent "What are some major events in Tokyo in 2025?" "s$RANDOM$RANDOM"; }
t5(){ ask llm_auditor "Double check this: You can take a direct train from Hawaii to Japan." "s$RANDOM$RANDOM"; }
retry "Start web server" "" start_web
retry "Travel Scout answered (Tokyo events)" '"author"' t2
retry "Auditor: critic + reviser ran" 'reviser' t5
pkill -f "adk web" 2>/dev/null

printf "\n${G}════════ ALL DONE ════════${N}\n"
printf "${Y}Wait 30-60 seconds, then click 'Check my progress' on every task.${N}\n\n"
EOS
bash ~/solve.sh
