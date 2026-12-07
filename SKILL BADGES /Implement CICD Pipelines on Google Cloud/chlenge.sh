# ===== TASK 1: Setup =====
read -p "Enter Region:- " REGION
export REGION
export PROJECT_ID=$(gcloud config get-value project)
export PROJECT_NUMBER=$(gcloud projects describe $PROJECT_ID --format='value(projectNumber)')
export ZONE=$(gcloud compute zones list --filter="region:$REGION" --format="value(name)" --limit=1)
gcloud config set compute/region $REGION
echo "Project: $PROJECT_ID | Region: $REGION | Zone: $ZONE"

gcloud storage buckets create --project=$PROJECT_ID gs://${PROJECT_ID}_cloudbuild
gcloud artifacts repositories create cicd-challenge --description="Image registry for tutorial web app" --repository-format=docker --location=$REGION
gcloud container clusters create cd-staging --node-locations=$ZONE --num-nodes=1
gcloud container clusters create cd-production --node-locations=$ZONE --num-nodes=1

# ===== TASK 2: Build and push image =====
cd ~/
git clone https://github.com/GoogleCloudPlatform/cloud-deploy-tutorials.git
cd cloud-deploy-tutorials
git checkout c3cae80 --quiet
cd tutorials/base
envsubst < clouddeploy-config/skaffold.yaml.template > web/skaffold.yaml
cd web
skaffold build --interactive=false --default-repo $REGION-docker.pkg.dev/$PROJECT_ID/cicd-challenge --file-output artifacts.json
cd ..
gcloud artifacts docker images list $REGION-docker.pkg.dev/$PROJECT_ID/cicd-challenge

# ===== TASK 3: Pipeline, contexts, namespaces, targets =====
cp clouddeploy-config/delivery-pipeline.yaml.template clouddeploy-config/delivery-pipeline.yaml
sed -i "s/targetId: staging/targetId: cd-staging/" clouddeploy-config/delivery-pipeline.yaml
sed -i "s/targetId: prod/targetId: cd-production/" clouddeploy-config/delivery-pipeline.yaml
sed -i "/targetId: test/d" clouddeploy-config/delivery-pipeline.yaml
gcloud config set deploy/region $REGION
gcloud beta deploy apply --file clouddeploy-config/delivery-pipeline.yaml
gcloud beta deploy delivery-pipelines describe web-app

gcloud container clusters get-credentials cd-staging --region $REGION
kubectl config rename-context gke_${PROJECT_ID}_${REGION}_cd-staging cd-staging
gcloud container clusters get-credentials cd-production --region $REGION
kubectl config rename-context gke_${PROJECT_ID}_${REGION}_cd-production cd-production
kubectl --context cd-staging apply -f kubernetes-config/web-app-namespace.yaml
kubectl --context cd-production apply -f kubernetes-config/web-app-namespace.yaml

envsubst < clouddeploy-config/target-staging.yaml.template > clouddeploy-config/target-cd-staging.yaml
envsubst < clouddeploy-config/target-prod.yaml.template > clouddeploy-config/target-cd-production.yaml
sed -i "s/staging/cd-staging/" clouddeploy-config/target-cd-staging.yaml
sed -i "s/prod/cd-production/" clouddeploy-config/target-cd-production.yaml
gcloud beta deploy apply --file clouddeploy-config/target-cd-staging.yaml
gcloud beta deploy apply --file clouddeploy-config/target-cd-production.yaml

# ===== TASK 4: Release web-app-001 =====
gcloud beta deploy releases create web-app-001 --delivery-pipeline web-app --build-artifacts web/artifacts.json --source web/
sleep 150
gcloud beta deploy rollouts list --delivery-pipeline web-app --release web-app-001

# ===== TASK 5: Promote to production and approve =====
gcloud beta deploy releases promote --delivery-pipeline web-app --release web-app-001 --quiet
sleep 20
gcloud beta deploy rollouts approve web-app-001-to-cd-production-0001 --delivery-pipeline web-app --release web-app-001 --quiet
gcloud beta deploy rollouts list --delivery-pipeline web-app --release web-app-001

# ===== TASK 6: Change app and release web-app-002 =====
sed -i '24s|.*|\tfmt.Fprintf(w, "leeroooooy app v2!!\\n")|' web/leeroy-app/app.go
sed -n '24p' web/leeroy-app/app.go
cd web
skaffold build --interactive=false --default-repo $REGION-docker.pkg.dev/$PROJECT_ID/cicd-challenge --file-output artifacts.json
cd ..
gcloud beta deploy releases create web-app-002 --delivery-pipeline web-app --build-artifacts web/artifacts.json --source web/
sleep 150
gcloud beta deploy rollouts list --delivery-pipeline web-app --release web-app-002

# ===== TASK 7: Rollback staging to web-app-001 =====
gcloud deploy targets rollback cd-staging --delivery-pipeline=web-app --release=web-app-001 --quiet
sleep 60
gcloud beta deploy rollouts list --delivery-pipeline web-app --release web-app-001

echo -e "\n\033[1;32m=====================================================\033[0m"
echo -e "\033[1;32m   🎉 LAB COMPLETED SUCCESSFULLY BY PERKVERSE!      \033[0m"
echo -e "\033[1;32m   👉 Subscribe for Next Labs: youtube.com/@PerkVers \033[0m"
echo -e "\033[1;32m=====================================================\033[0m\n"
