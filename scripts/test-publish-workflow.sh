#!/bin/sh
# Runs the shell of the resolve, identity, secrets, Gradle version and snapshot upload steps of
# .github/workflows/publish.yml against a throwaway repository, a stubbed gh and a stubbed gradlew.
set -u

root=$(cd "$(dirname "$0")/.." && pwd)
workflow=$root/.github/workflows/publish.yml
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT HUP INT TERM
fails=0

# Prints the body of the `run: |` block of the step with the given name.
step_script() {
    awk -v name="$1" '
        $0 ~ "^ *- name: " name "$" { found = 1; next }
        found && !body && /^ *- name: / { exit }
        found && !body && /^ *run: \|$/ { body = 1; indent = index($0, "r") + 1; next }
        body {
            if ($0 ~ /^ *$/) { print ""; next }
            if (index($0, substr("                                        ", 1, indent)) != 1) { exit }
            print substr($0, indent + 1)
        }
    ' "$workflow"
}

step_script 'Resolve channel, version and commit' >"$work/resolve.sh"
step_script 'Verify publication identity' >"$work/identity.sh"
step_script 'Check the publishing secrets' >"$work/secrets.sh"
step_script 'Check the version Gradle publishes' >"$work/gradle-version.sh"
step_script 'Publish the snapshot to Maven Central' >"$work/snapshot-upload.sh"
for script in resolve.sh identity.sh secrets.sh gradle-version.sh snapshot-upload.sh; do
    if [ ! -s "$work/$script" ]; then
        echo "FAIL: cannot extract $script from $workflow" >&2
        exit 1
    fi
done

expect() {
    name=$1 want=$2 got=$3
    if [ "$want" != "$got" ]; then
        echo "FAIL: $name (want exit $want, got $got)" >&2
        fails=$((fails + 1))
    else
        echo "ok: $name"
    fi
}

expect_output() {
    name=$1 want=$2
    if ! grep -Fxq "$want" "$work/output"; then
        echo "FAIL: $name (no line '$want' in the step output)" >&2
        sed 's/^/  /' "$work/output" >&2
        fails=$((fails + 1))
    else
        echo "ok: $name"
    fi
}

# The throwaway repository: main holds the tagged release, dev one commit more,
# and a feature commit that never reached main carries a stray tag.
repo=$work/repo
mkdir -p "$repo" "$work/bin"
cd "$repo" || exit 1
git init -q -b main . || exit 1
git config user.email t@example.com
git config user.name t
git config commit.gpgsign false
git config tag.gpgsign false
echo 1.2.3 >version.txt
git add version.txt && git commit -q -m "chore(release): 1.2.3"
git tag v1.2.3
release_sha=$(git rev-parse HEAD)
git tag v1.2.4
git switch -q -c dev
echo work >dev.txt
git add dev.txt && git commit -q -m "feat: work on dev"
dev_sha=$(git rev-parse HEAD)
git switch -q -c feature main
echo 9.9.9 >version.txt
git commit -q -am "chore: stray"
git tag v9.9.9
stray_sha=$(git rev-parse HEAD)
git update-ref refs/remotes/origin/main "$release_sha"
git switch -q main

cat >"$work/bin/gh" <<EOF
#!/bin/sh
echo "\${GH_TIP:-$dev_sha}"
EOF
chmod +x "$work/bin/gh"

# Arguments are NAME=value overrides of the step environment.
resolve() {
    : >"$work/output"
    env PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/output" GITHUB_REPOSITORY=quokkify/archgate \
        EVENT_NAME=push INPUT_VERSION= INPUT_TAG= INPUT_SHA= INPUT_PLUGIN_PORTAL_ONLY= \
        RUN_CONCLUSION= RUN_EVENT= RUN_BRANCH= RUN_REPOSITORY= RUN_SHA= GH_TIP= \
        "$@" bash "$work/resolve.sh" >/dev/null 2>&1
}

identity() {
    git -C "$repo" checkout -q --detach "$1" || return 99
    (cd "$repo" && env CHANNEL="$2" VERSION="$3" TAG="$4" REF="$5" bash "$work/identity.sh" >/dev/null 2>&1)
}

# resolve: release call
resolve INPUT_VERSION=1.2.3 INPUT_TAG=v1.2.3 INPUT_SHA="$release_sha"; expect "release call resolves" 0 $?
expect_output "release call is the release channel" "channel=release"
expect_output "release call checks out the given commit" "ref=$release_sha"
resolve INPUT_VERSION=1.2.3 INPUT_TAG=v1.2.4 INPUT_SHA="$release_sha"; expect "release call with a tag for another version fails" 1 $?
resolve INPUT_VERSION=1.2 INPUT_TAG=v1.2 INPUT_SHA="$release_sha"; expect "release call with a malformed version fails" 1 $?
resolve INPUT_VERSION=1.2.3 INPUT_TAG=v1.2.3 INPUT_SHA=main; expect "release call without a full SHA fails" 1 $?

# resolve: manual run
resolve EVENT_NAME=workflow_dispatch INPUT_TAG=v1.2.3; expect "dispatch with a release tag resolves" 0 $?
expect_output "dispatch checks out the tag" "ref=refs/tags/v1.2.3"
expect_output "dispatch publishes to Maven Central by default" "plugin-portal-only=false"
resolve EVENT_NAME=workflow_dispatch INPUT_TAG=v1.2.3 INPUT_PLUGIN_PORTAL_ONLY=true; expect "dispatch for the Plugin Portal only resolves" 0 $?
expect_output "dispatch keeps the Plugin Portal only switch" "plugin-portal-only=true"
for tag in 1.2.3 v1.2 v1.2.3-rc.1 v01.2.3 ''; do
    resolve EVENT_NAME=workflow_dispatch INPUT_TAG="$tag"; expect "dispatch with malformed tag '$tag' fails" 1 $?
done

# resolve: snapshot
snapshot() {
    resolve EVENT_NAME=workflow_run RUN_CONCLUSION=success RUN_EVENT=push RUN_BRANCH=dev \
        RUN_REPOSITORY=quokkify/archgate RUN_SHA="$dev_sha" "$@"
}
snapshot; expect "green push build of the dev tip resolves" 0 $?
expect_output "snapshot channel" "channel=snapshot"
expect_output "snapshot version" "version=dev-SNAPSHOT"
expect_output "snapshot commit" "ref=$dev_sha"
expect_output "snapshot never goes to the Plugin Portal" "plugin-portal-only=false"
snapshot RUN_BRANCH=main; expect "build of another branch exits cleanly" 0 $?
expect_output "build of another branch publishes nothing" "channel="
snapshot RUN_CONCLUSION=failure; expect "failed build exits cleanly" 0 $?
expect_output "failed build publishes nothing" "channel="
snapshot RUN_EVENT=pull_request; expect "pull request build exits cleanly" 0 $?
expect_output "pull request build publishes nothing" "channel="
snapshot RUN_REPOSITORY=someone/archgate; expect "build of a fork exits cleanly" 0 $?
expect_output "build of a fork publishes nothing" "channel="
snapshot GH_TIP="$release_sha"; expect "build of a stale dev commit exits cleanly" 0 $?
expect_output "build of a stale dev commit publishes nothing" "channel="
resolve EVENT_NAME=schedule; expect "unexpected event fails" 1 $?

# identity
identity "$release_sha" release 1.2.3 v1.2.3 "$release_sha"; expect "release on main passes" 0 $?
identity v1.2.3 release 1.2.3 v1.2.3 refs/tags/v1.2.3; expect "dispatch of a tag on main passes" 0 $?
identity "$release_sha" release 1.2.4 v1.2.4 "$release_sha"; expect "version.txt that differs from the version fails" 1 $?
identity "$release_sha" release 1.2.3 v1.2.4 "$release_sha"; expect "tag that does not match the version fails" 1 $?
identity "$dev_sha" release 1.2.3 v1.2.3 "$dev_sha"; expect "tag on another commit fails" 1 $?
identity "$stray_sha" release 9.9.9 v9.9.9 "$stray_sha"; expect "tag on a commit that is not on main fails" 1 $?
identity "$release_sha" release 1.2.5 v1.2.5 "$release_sha"; expect "missing tag fails" 1 $?
identity "$release_sha" release 1.2.3 v1.2.3 "$dev_sha"; expect "checkout that is not the requested commit fails" 1 $?
identity "$dev_sha" snapshot dev-SNAPSHOT "" "$dev_sha"; expect "snapshot passes" 0 $?
identity "$dev_sha" snapshot 1.2.3 "" "$dev_sha"; expect "snapshot with a release version fails" 1 $?
identity "$dev_sha" other dev-SNAPSHOT "" "$dev_sha"; expect "unknown channel fails" 1 $?

# secrets: every name is set unless overridden with NAME=
secrets() {
    env MAVEN_CENTRAL_USERNAME=u MAVEN_CENTRAL_PASSWORD=p SIGNING_IN_MEMORY_KEY=k GRADLE_PUBLISH_KEY=g \
        GRADLE_PUBLISH_SECRET=s PLUGIN_PORTAL_ONLY=false "$@" sh "$work/secrets.sh" >/dev/null 2>&1
}
secrets CHANNEL=release; expect "release with every secret passes" 0 $?
secrets CHANNEL=release GRADLE_PUBLISH_KEY=; expect "release without the Plugin Portal key fails" 1 $?
secrets CHANNEL=release MAVEN_CENTRAL_PASSWORD=; expect "release without the Central token fails" 1 $?
secrets CHANNEL=release PLUGIN_PORTAL_ONLY=true MAVEN_CENTRAL_USERNAME= MAVEN_CENTRAL_PASSWORD=
expect "Plugin Portal only run without the Central token passes" 0 $?
secrets CHANNEL=release PLUGIN_PORTAL_ONLY=true SIGNING_IN_MEMORY_KEY=
expect "Plugin Portal only run without the signing key fails" 1 $?
secrets CHANNEL=snapshot GRADLE_PUBLISH_KEY= GRADLE_PUBLISH_SECRET=; expect "snapshot without Plugin Portal secrets passes" 0 $?
secrets CHANNEL=snapshot SIGNING_IN_MEMORY_KEY=; expect "snapshot without the signing key fails" 1 $?

# A stub gradlew: logs its arguments and prints the version of a release build or of any other build.
gradle_dir=$work/gradle
mkdir -p "$gradle_dir"
cat >"$gradle_dir/gradlew" <<'STUB'
#!/bin/sh
echo "$*" >>"$GRADLEW_LOG"
case " $* " in
*" properties "*)
    case " $* " in
    *" -Prelease=true "*) echo "version: $STUB_RELEASE_VERSION" ;;
    *) echo "version: $STUB_OTHER_VERSION" ;;
    esac
    echo "group: dev.quokkify.archgate"
    ;;
esac
STUB
chmod +x "$gradle_dir/gradlew"

# Arguments: the extracted step, then NAME=value overrides of its environment.
gradle_step() {
    script=$1
    shift
    : >"$work/gradlew.log"
    (cd "$gradle_dir" && env PATH="$work/bin:$PATH" GRADLEW_LOG="$work/gradlew.log" GITHUB_REPOSITORY=quokkify/archgate \
        STUB_RELEASE_VERSION=1.2.3 STUB_OTHER_VERSION=dev-SNAPSHOT GH_TIP= SIGNING_IN_MEMORY_KEY_ID= "$@" \
        bash "$work/$script" >/dev/null 2>&1)
}

gradle_step gradle-version.sh CHANNEL=release VERSION=1.2.3
expect "release whose Gradle version is the release version passes" 0 $?
gradle_step gradle-version.sh CHANNEL=release VERSION=1.2.3 STUB_RELEASE_VERSION=1.2.4
expect "release whose Gradle version differs fails" 1 $?
gradle_step gradle-version.sh CHANNEL=release VERSION=1.2.3 STUB_RELEASE_VERSION=dev-SNAPSHOT
expect "release that Gradle would publish as dev-SNAPSHOT fails" 1 $?
gradle_step gradle-version.sh CHANNEL=snapshot VERSION=dev-SNAPSHOT
expect "snapshot whose Gradle version is dev-SNAPSHOT passes" 0 $?
gradle_step gradle-version.sh CHANNEL=snapshot VERSION=dev-SNAPSHOT STUB_OTHER_VERSION=1.2.3
expect "snapshot that Gradle would publish as a release version fails" 1 $?
gradle_step gradle-version.sh CHANNEL=snapshot VERSION=dev-SNAPSHOT STUB_OTHER_VERSION=
expect "snapshot without a Gradle version fails" 1 $?

gradle_step snapshot-upload.sh SNAPSHOT_SHA="$dev_sha"; expect "snapshot of the dev tip uploads" 0 $?
if grep -Fxq publishToMavenCentral "$work/gradlew.log"; then
    echo "ok: snapshot of the dev tip runs publishToMavenCentral"
else
    echo "FAIL: snapshot of the dev tip did not run publishToMavenCentral" >&2
    fails=$((fails + 1))
fi
gradle_step snapshot-upload.sh SNAPSHOT_SHA="$dev_sha" GH_TIP="$release_sha"
expect "snapshot overtaken while queued exits cleanly" 0 $?
if [ -s "$work/gradlew.log" ]; then
    echo "FAIL: snapshot overtaken while queued still ran Gradle" >&2
    fails=$((fails + 1))
else
    echo "ok: snapshot overtaken while queued uploads nothing"
fi

if [ "$fails" -ne 0 ]; then
    echo "$fails check(s) failed" >&2
    exit 1
fi
echo "all checks passed"
