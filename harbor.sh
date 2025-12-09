#!/bin/bash
set -e

###############################################
#               CONFIGURATION                 #
###############################################

HARBOR_URL="192.168.56.123"
HARBOR_PROJECT="projet1"

# Nom d'image = nom du dossier du projet
IMAGE_NAME=$(basename "$PWD")

DOCKERFILE_PATH="."
TRIVY_SCAN=true
UPDATE_PACKAGES=true

###############################################
#           RECUP INFO GIT                    #
###############################################

COMMIT=$(git rev-parse --short HEAD)
DATE=$(date +"%Y%m%d-%H%M")
BRANCH=$(git rev-parse --abbrev-ref HEAD | tr '/' '-')

if [[ "$BRANCH" == "main" || "$BRANCH" == "master" ]]; then
    TYPE="prod"
elif [[ "$BRANCH" == *"fix"* ]]; then
    TYPE="fix"
elif [[ "$BRANCH" == *"dev"* ]]; then
    TYPE="dev"
else
    TYPE=$BRANCH
fi

TAG="${TYPE}-${DATE}-${COMMIT}"

echo "-----------------------------------"
echo " Build Info"
echo " Commit : $COMMIT"
echo " Date   : $DATE"
echo " Branch : $BRANCH"
echo " Tag    : $TAG"
echo " Image  : $IMAGE_NAME"
echo "-----------------------------------"

###############################################
#                 BUILD IMAGE                 #
###############################################

IMAGE_FULL="$HARBOR_URL/$HARBOR_PROJECT/$IMAGE_NAME"

echo "[1] Docker build..."
docker build -t "$IMAGE_FULL:$TAG" -t "$IMAGE_FULL:latest" "$DOCKERFILE_PATH"

###############################################
#              LOGIN HARBOR                   #
###############################################

echo "[2] Docker login Harbor..."
docker login "$HARBOR_URL"

###############################################
#             PUSH IMAGE TO HARBOR            #
###############################################

echo "[3] Push images..."
docker push "$IMAGE_FULL:$TAG"
docker push "$IMAGE_FULL:latest"

###############################################
#             TRIVY SCAN (OPTION)             #
###############################################

if [ "$TRIVY_SCAN" = true ]; then
    echo "[4] Trivy scan..."
    trivy image --severity HIGH,CRITICAL "$IMAGE_FULL:$TAG" > trivy.log

    if grep -qE "CRITICAL|HIGH" trivy.log; then
        echo "⚠️ Vulnérabilités détectées !"

        if [ "$UPDATE_PACKAGES" = true ]; then
            echo "[5] Tentative de correction..."

            FROM=$(grep "^FROM" Dockerfile | head -1)

            cat <<EOF > Dockerfile.patched
$FROM
RUN apt-get update && apt-get upgrade -y || true
$(grep -v "^FROM" Dockerfile)
EOF

            docker build -f Dockerfile.patched -t "$IMAGE_FULL:$TAG-patched" .
            docker push "$IMAGE_FULL:$TAG-patched"

            echo "Image corrigée poussée : $IMAGE_FULL:$TAG-patched"
        fi
    else
        echo "✔️ Aucun HIGH/CRITICAL détecté"
    fi
fi

echo "-----------------------------------"
echo " Build + Push terminé"
echo " Tag = $TAG"
echo " Image = $IMAGE_NAME"
echo "-----------------------------------"
