PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
read -p "Enter Region :- " REGION
read -p "Enter Model :- " MODEL
B=gs://$PROJECT_ID-agent-bucket

cd ~ && gcloud storage cp -r gs://$PROJECT_ID-assets/multi-agent-system-skills-starter .
cd ~/multi-agent-system-skills-starter

cat > .env <<EOF
export GOOGLE_CLOUD_PROJECT="$PROJECT_ID"
export GOOGLE_CLOUD_LOCATION="global"
export GOOGLE_GENAI_USE_VERTEXAI=true
export REGION=$REGION
export MODEL=$MODEL
EOF
source .env

python3 - <<'PY'
import re
def sub(p, pat, rep, count=0, fl=0):
    s = open(p).read()
    s, n = re.subn(pat, lambda m: rep, s, count=count, flags=fl)
    open(p, 'w').write(s); print(p, "->", n, "change(s)")

RULE = "Do not try to invoke any skills or tools directly. Do not output raw function calls or JSON payloads. Do not call any function named 'skills_search'. Provide your research findings directly as a plain text summary."
sub("agents/researcher/skills/SKILL.md", r"^.*TODO.*$", RULE, 1, re.M)
sub("agents/researcher/agent.py", r"tools\s*=\s*\[\s*None\s*\]", "tools=[researcher_toolset]")
sub("agents/judge/agent.py", r"output_schema\s*=\s*None", "output_schema=JudgeFeedback")
sub("agents/judge/agent.py", r"disallow_transfer_to_parent\s*=\s*\w+", "disallow_transfer_to_parent=True")
sub("agents/judge/agent.py", r"disallow_transfer_to_peers\s*=\s*\w+", "disallow_transfer_to_peers=True")
sub("agents/content_builder/skills/SKILL.md", r"^.*TODO.*$", "You MUST run the validation script tool check_format to verify the formatting of the generated course module before finalizing your output.", 1, re.M)
sub("agents/content_builder/agent.py", r"tools\s*=\s*\[\s*None\s*\]", "tools=[content_builder_toolset]")
o = "agents/orchestrator/agent.py"
sub(o, r"after_agent_callback\s*=\s*None", 'after_agent_callback=create_save_output_callback("judge_feedback")', 1)
sub(o, r"actions\s*=\s*None", "actions=EventActions(escalate=True)", 1)
sub(o, r"\[None\]", "[researcher, judge, escalation_checker]", 1)
sub(o, r"\[None\]", "[research_loop, content_builder]", 1)
PY

# ===== TASK 3 FIX (check_format.py) : yahan code aayega =====

sed -i 's|YOUR_GCLOUD_COMMAND_HERE|$(gcloud config get-value project)|; s|YOUR_REGION_VARIABLE_HERE|global|; s|YOUR_LOCAL_JUDGE_URL|http://localhost:8002/a2a/agent/.well-known/agent-card.json|; s|YOUR_LOCAL_CONTENT_BUILDER_URL|http://localhost:8003/a2a/agent/.well-known/agent-card.json|' run_local.sh

for f in agents/researcher/skills/SKILL.md agents/researcher/agent.py agents/judge/agent.py \
         agents/content_builder/skills/scripts/check_format.py agents/content_builder/skills/SKILL.md \
         agents/content_builder/agent.py agents/orchestrator/agent.py run_local.sh; do
  gcloud storage cp $f $B/$f --quiet
done

E="GOOGLE_CLOUD_PROJECT=$GOOGLE_CLOUD_PROJECT,GOOGLE_CLOUD_LOCATION=$GOOGLE_CLOUD_LOCATION,GOOGLE_GENAI_USE_VERTEXAI=true,MODEL=$MODEL"
gcloud artifacts repositories create cloud-run-source-deploy --repository-format=docker --location=$REGION --quiet 2>/dev/null || true
dep() {
  for i in 1 2 3; do
    gcloud run deploy "$1" --source "$2" --region $REGION --allow-unauthenticated --memory 512Mi --set-env-vars $E --quiet && return 0
    echo "Retrying $1 ($i/3)..."; sleep 5
  done
}
dep researcher agents/researcher/
dep judge agents/judge/ &
dep content-builder agents/content_builder/ &
wait
U() { gcloud run services describe $1 --region $REGION --format='value(status.url)'; }
gcloud run deploy orchestrator --source agents/orchestrator/ --region $REGION --allow-unauthenticated --memory 512Mi --quiet \
 --set-env-vars RESEARCHER_AGENT_CARD_URL=$(U researcher)/a2a/agent/.well-known/agent-card.json,JUDGE_AGENT_CARD_URL=$(U judge)/a2a/agent/.well-known/agent-card.json,CONTENT_BUILDER_AGENT_CARD_URL=$(U content-builder)/a2a/agent/.well-known/agent-card.json,$E
gcloud run deploy course-creator --source app --region $REGION --allow-unauthenticated --memory 512Mi --quiet \
 --set-env-vars AGENT_SERVER_URL=$(U orchestrator),GOOGLE_CLOUD_PROJECT=$GOOGLE_CLOUD_PROJECT
U course-creator
echo "=== Services check ==="
gcloud run services list --region $REGION --format='table(metadata.name,status.url)'
for s in researcher judge content-builder; do
  echo -n "$s agent card: "; curl -s -o /dev/null -w "%{http_code}\n" $(U $s)/a2a/agent/.well-known/agent-card.json
done

gen() {
  echo "Sending request to $1 ..."
  curl -N -s -m 900 -X POST "$1/api/chat_stream" -H 'Content-Type: application/json' \
    -d '{"message":"Create a course about the history of coffee."}' -o /tmp/out.txt -w "HTTP %{http_code}\n"
  head -c 800 /tmp/out.txt; echo
}
wait_port() { for i in $(seq 1 90); do (echo >/dev/tcp/localhost/$1) 2>/dev/null && return 0; sleep 2; done; return 1; }

echo "=== TASK 5: Local test ==="
cd ~/multi-agent-system-skills-starter && source .env && chmod +x run_local.sh
nohup ./run_local.sh > local.log 2>&1 &
for p in 8001 8002 8003 8004 8080; do echo -n "Waiting for port $p ... "; wait_port $p && echo up || echo TIMEOUT; done
sleep 8
gen http://localhost:8080
echo "--- local log ---"; tail -n 25 local.log
pkill -f uvicorn; pkill -f run_local.sh

echo "=== TASK 6: Deployed frontend test ==="
gen $(U course-creator)
echo "Frontend: $(U course-creator)"
