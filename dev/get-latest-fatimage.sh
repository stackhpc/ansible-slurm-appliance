#!/bin/bash
set -e
set -o pipefail
# set -x

tmpdir=$(mktemp -d --tmpdir get-latest-fatimage.XXXXXXXXXX)

current_branch=$(git rev-parse --abbrev-ref HEAD)
echo "Fetching latest fatimage builds for branch $current_branch..."
gh run list -b "$current_branch" -w .github/workflows/fatimage.yml --json name,conclusion,databaseId,url > "$tmpdir/last-builds.json"

last_run="$(jq -r '.[0]|select(.conclusion == "success")|.databaseId'  "$tmpdir/last-builds.json")"

if [ -z "$last_run" ]; then
	echo "E: last run is not completed?"
	jq .  "$tmpdir/last-builds.json"
	exit 1
fi
last_run_url="$(jq -r '.[0].url'  "$tmpdir/last-builds.json")"

echo "Fetching image details artifacts for fatimage build $last_run..."


rl8=$(gh run download -D "$tmpdir" -n image-details-openhpc-RL8 "$last_run" \
	&& cd "$tmpdir" && cat image-name.txt)
rm "$tmpdir"/image*.txt
rl9=$(gh run download -D "$tmpdir" -n image-details-openhpc-RL9 "$last_run" \
	&& cd "$tmpdir" && cat image-name.txt)

cat > environments/.stackhpc/tofu/cluster_image.auto.tfvars.json <<EOF
{
  "cluster_image": {
    "RL8": "$rl8",
    "RL9": "$rl9"
  }
}
EOF

if [ "$(git diff --raw environments/.stackhpc/tofu/cluster_image.auto.tfvars.json | wc -l)" = 1 ]; then
	git add -u environments/.stackhpc/tofu/cluster_image.auto.tfvars.json
	git commit -m "Bump fatimage

run: $last_run_url"
	git show
else
echo "No change to cluster_image.auto.tfvars.json..."
fi

rm -rf "$tmpdir"
