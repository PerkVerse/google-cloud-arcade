main() {
PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
PROJECT_NUMBER=$(gcloud projects describe "$PROJECT_ID" --format="value(projectNumber)")
DEF_REGION=$(gcloud config get-value compute/region 2>/dev/null)
[ -z "$DEF_REGION" ] || [ "$DEF_REGION" = "(unset)" ] && DEF_REGION="us-west1"

read -p "Enter Region [$DEF_REGION] :- " REGION; REGION=${REGION:-$DEF_REGION}
read -p "Enter Pub Sub topic name [${PROJECT_ID}-topic] :- " TOPIC; TOPIC=${TOPIC:-${PROJECT_ID}-topic}

SUB="${TOPIC}-sub"
SERVICE="pubsub-events"
TRIGGER="pubsub-events-trigger"
SA="${PROJECT_NUMBER}-compute@developer.gserviceaccount.com"

gcloud config set compute/region "$REGION" >/dev/null 2>&1
gcloud config set run/region "$REGION" >/dev/null 2>&1
gcloud config set eventarc/location "$REGION" >/dev/null 2>&1

run() {
  local n=1
  while [ $n -le 15 ]; do
    echo "[$n/15] $1"
    if eval "$2" >/tmp/out.txt 2>&1; then echo "OK"; return 0; fi
    tail -n 2 /tmp/out.txt; sleep 10; n=$((n+1))
  done
  echo "FAILED: $1"
}

soft() {
  echo "[optional] $1"
  if eval "$2" >/dev/null 2>&1; then echo "OK"; else echo "Skipped (not needed)"; fi
}

run "Enabling APIs" "gcloud services enable eventarc.googleapis.com logging.googleapis.com cloudbuild.googleapis.com run.googleapis.com pubsub.googleapis.com artifactregistry.googleapis.com"

soft "Eventarc receiver role" "gcloud projects add-iam-policy-binding $PROJECT_ID --member=serviceAccount:$SA --role=roles/eventarc.eventReceiver --condition=None"

run "Task 1: Topic" "gcloud pubsub topics describe $TOPIC >/dev/null 2>&1 || gcloud pubsub topics create $TOPIC"
run "Task 1: Subscription" "gcloud pubsub subscriptions describe $SUB >/dev/null 2>&1 || gcloud pubsub subscriptions create $SUB --topic=$TOPIC"

run "Task 2: Cloud Run" "gcloud run services describe $SERVICE --region=$REGION >/dev/null 2>&1 || gcloud run deploy $SERVICE --image=gcr.io/cloudrun/hello --region=$REGION --allow-unauthenticated --quiet || gcloud run deploy $SERVICE --image=gcr.io/cloudrun/hello --region=$REGION --no-allow-unauthenticated --quiet"

run "Task 3: Trigger" "gcloud eventarc triggers describe $TRIGGER --location=$REGION >/dev/null 2>&1 || gcloud eventarc triggers create $TRIGGER --location=$REGION --destination-run-service=$SERVICE --destination-run-region=$REGION --event-filters='type=google.cloud.pubsub.topic.v1.messagePublished' --transport-topic=$TOPIC --service-account=$SA"

echo "Waiting 40s for trigger to become active..."; sleep 40
run "Task 3: Publish message" "gcloud pubsub topics publish $TOPIC --message='Hello from Eventarc'"
sleep 5
soft "Second test message" "gcloud pubsub topics publish $TOPIC --message='Hello again'"

echo "DONE. Ab lab page pe Check my progress click karo."
}
main
