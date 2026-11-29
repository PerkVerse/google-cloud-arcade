main() {
  read -p "Enter Region:- " REGION
  read -p "Enter Zone:- " ZONE
  export PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
  echo "Project: $PROJECT_ID | Region: $REGION | Zone: $ZONE"
  gcloud config set compute/region $REGION
  gcloud config set compute/zone $ZONE

  echo "=== Task 2: Service account devops ==="
  gcloud iam service-accounts create devops --display-name="devops"

  echo "=== Task 3: IAM roles ==="
  export SA=devops@$PROJECT_ID.iam.gserviceaccount.com
  gcloud projects add-iam-policy-binding $PROJECT_ID --member="serviceAccount:$SA" --role="roles/iam.serviceAccountUser"
  gcloud projects add-iam-policy-binding $PROJECT_ID --member="serviceAccount:$SA" --role="roles/compute.instanceAdmin"

  echo "=== Task 4: VM vm-2 ==="
  gcloud compute instances create vm-2 --zone=$ZONE --service-account=$SA --scopes=https://www.googleapis.com/auth/cloud-platform
  echo "Waiting for vm-2 to boot..."
  sleep 30
  gcloud compute ssh vm-2 --zone=$ZONE --quiet --command="gcloud compute instances list"

  echo "=== Task 5: Custom role ==="
cat > role-definition.yaml <<EOF
title: "Cloud SQL Custom Role"
description: "Custom role with Cloud SQL connect and get permissions"
stage: "GA"
includedPermissions:
- cloudsql.instances.connect
- cloudsql.instances.get
EOF
  gcloud iam roles create cloudsql_custom_role --project=$PROJECT_ID --file=role-definition.yaml

  echo "=== Task 6: BigQuery service account and VM ==="
  gcloud iam service-accounts create bigquery-qwiklab --display-name="bigquery-qwiklab"
  export BQ_SA=bigquery-qwiklab@$PROJECT_ID.iam.gserviceaccount.com
  gcloud projects add-iam-policy-binding $PROJECT_ID --member="serviceAccount:$BQ_SA" --role="roles/bigquery.dataViewer"
  gcloud projects add-iam-policy-binding $PROJECT_ID --member="serviceAccount:$BQ_SA" --role="roles/bigquery.user"
  gcloud compute instances create bigquery-instance --zone=$ZONE --service-account=$BQ_SA --scopes=https://www.googleapis.com/auth/cloud-platform
  echo "Waiting for bigquery-instance to boot..."
  sleep 30

  echo "=== Connecting to bigquery-instance ==="
  gcloud compute ssh bigquery-instance --zone=$ZONE --quiet
}
main
