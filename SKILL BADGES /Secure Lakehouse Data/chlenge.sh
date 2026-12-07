export PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
echo "Project: $PROJECT_ID"

echo "=== Task 1: Create connection ==="
bq mk --connection --location=US --connection_type=CLOUD_RESOURCE my-connection

echo "=== Task 2: Grant Storage Object Viewer ==="
export SA=$(bq show --connection --format=json $PROJECT_ID.US.my-connection | jq -r '.cloudResource.serviceAccountId')
echo "Service account: $SA"
gcloud projects add-iam-policy-binding $PROJECT_ID --member="serviceAccount:$SA" --role="roles/storage.objectViewer"
sleep 45

echo "=== Task 3: Create dataset and Lakehouse table ==="
bq mk --location=US demo_dataset
cat > /tmp/customer_schema.json << 'EOF'
[
  {"name":"customer_id","type":"INTEGER","mode":"REQUIRED"},
  {"name":"first_name","type":"STRING","mode":"REQUIRED"},
  {"name":"last_name","type":"STRING","mode":"REQUIRED"},
  {"name":"company","type":"STRING","mode":"NULLABLE"},
  {"name":"address","type":"STRING","mode":"NULLABLE"},
  {"name":"city","type":"STRING","mode":"NULLABLE"},
  {"name":"state","type":"STRING","mode":"NULLABLE"},
  {"name":"country","type":"STRING","mode":"NULLABLE"},
  {"name":"postal_code","type":"STRING","mode":"NULLABLE"},
  {"name":"phone","type":"STRING","mode":"NULLABLE"},
  {"name":"fax","type":"STRING","mode":"NULLABLE"},
  {"name":"email","type":"STRING","mode":"REQUIRED"},
  {"name":"support_rep_id","type":"INTEGER","mode":"NULLABLE"}
]
EOF
bq mkdef --connection_id=$PROJECT_ID.US.my-connection --source_format=CSV "gs://$PROJECT_ID/customer.csv" > /tmp/customer_def.json
bq mk --table --external_table_definition=/tmp/customer_def.json demo_dataset.biglake_table /tmp/customer_schema.json

echo "=== Task 4: Query the table ==="
bq query --use_legacy_sql=false "SELECT * FROM \`$PROJECT_ID.demo_dataset.biglake_table\` LIMIT 10"

echo "=== Task 5: Apply policy tags ==="
export TAXONOMY=$(gcloud data-catalog taxonomies list --location=us --format="value(name)" | head -1)
export POLICY_TAG=$(gcloud data-catalog taxonomies policy-tags list --taxonomy=$TAXONOMY --location=us --format="value(name)" | head -1)
echo "Policy tag: $POLICY_TAG"
bq show --schema --format=prettyjson demo_dataset.biglake_table > /tmp/bl_schema.json
jq --arg tag "$POLICY_TAG" 'map(if (.name=="address" or .name=="postal_code" or .name=="phone") then . + {policyTags:{names:[$tag]}} else . end)' /tmp/bl_schema.json > /tmp/bl_schema_tagged.json
bq update demo_dataset.biglake_table /tmp/bl_schema_tagged.json
echo "--- Expect Access Denied on the next query ---"
bq query --use_legacy_sql=false "SELECT * FROM \`$PROJECT_ID.demo_dataset.biglake_table\`"
echo "--- This one should work ---"
bq query --use_legacy_sql=false "SELECT * EXCEPT(address, phone, postal_code) FROM \`$PROJECT_ID.demo_dataset.biglake_table\` LIMIT 10"

echo "=== Task 6: External table, then upgrade ==="
cat > /tmp/invoice_schema.json << 'EOF'
[
  {"name":"invoice_id","type":"INTEGER","mode":"REQUIRED"},
  {"name":"customer_id","type":"INTEGER","mode":"REQUIRED"},
  {"name":"invoice_date","type":"TIMESTAMP","mode":"REQUIRED"},
  {"name":"billing_address","type":"STRING","mode":"NULLABLE"},
  {"name":"billing_city","type":"STRING","mode":"NULLABLE"},
  {"name":"billing_state","type":"STRING","mode":"NULLABLE"},
  {"name":"billing_country","type":"STRING","mode":"NULLABLE"},
  {"name":"billing_postal_code","type":"STRING","mode":"NULLABLE"},
  {"name":"total","type":"NUMERIC","mode":"REQUIRED"}
]
EOF
bq mkdef --source_format=CSV "gs://$PROJECT_ID/invoice.csv" > /tmp/invoice_plain_def.json
bq mk --table --external_table_definition=/tmp/invoice_plain_def.json demo_dataset.external_table /tmp/invoice_schema.json
bq mkdef --autodetect --connection_id=$PROJECT_ID.US.my-connection --source_format=CSV "gs://$PROJECT_ID/invoice.csv" > /tmp/tabledef.json
bq show --schema --format=prettyjson demo_dataset.external_table > /tmp/schema
bq update --external_table_definition=/tmp/tabledef.json --schema=/tmp/schema demo_dataset.external_table

echo "=== Final check ==="
bq show --format=prettyjson demo_dataset.external_table | grep -i connectionId

echo -e "\n\033[1;32m=====================================================\033[0m"
echo -e "\033[1;32m   🎉 LAB COMPLETED SUCCESSFULLY BY PERKVERSE!      \033[0m"
echo -e "\033[1;32m   👉 Subscribe for Next Labs: youtube.com/@PerkVers \033[0m"
echo -e "\033[1;32m=====================================================\033[0m\n"
