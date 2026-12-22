#!/bin/bash
set -e
set -o pipefail
# set -x

tmpdir=$(mktemp -d --tmpdir get-latest-fatimage.XXXXXXXXXX)

current_branch=$(git rev-parse --abbrev-ref HEAD)

gh_available=$( (which gh &> /dev/null && echo "true") || echo "false")
if $gh_available; then
    pr=$(gh pr list -H "$current_branch" --json number -L 1 | jq -r '.[0].number')
    echo "Found PR #$pr for this branch $current_branch"
else
    echo "Please install the github CLI (gh) to automatically add a comment linking to the build in the PR."
    echo "It is optional."
fi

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

if ! git diff --exit-code environments/.stackhpc/tofu/cluster_image.auto.tfvars.json &> /dev/null; then
    echo "E: git diff environments/.stackhpc/tofu/cluster_image.auto.tfvars.json found pending changes"
    echo "Not overwriting local changes. Please call $0 from a clean checkout"
    exit 1
fi

cat > environments/.stackhpc/tofu/cluster_image.auto.tfvars.json <<EOF
{
  "cluster_image": {
    "RL8": "$rl8",
    "RL9": "$rl9"
  }
}
EOF

if ! git diff --exit-code environments/.stackhpc/tofu/cluster_image.auto.tfvars.json &> /dev/null; then

    if ! git diff --exit-code --cached &> /dev/null; then
        echo "E: there are already staged changes in your git repository."
        echo "New fatimage names have been written. Please check changes and commit yourself."
        exit 1
    fi

    git add -u environments/.stackhpc/tofu/cluster_image.auto.tfvars.json
    git commit -m "Bump fatimage

run: $last_run_url"
    git show

    if [ -n "$pr" ] ; then
        echo "Adding comment to #$pr..."
        gh pr comment "$pr" --body "Rebuilt images in $last_run_url"
    fi
else
echo "No change to cluster_image.auto.tfvars.json..."
fi

rm -rf "$tmpdir"
