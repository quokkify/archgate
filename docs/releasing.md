# Releasing

ArchGate releases through the branch flow of the shared toolkit. The "Releasing" chapter of [ci-kit.md](ci-kit.md#releasing) is the reference for the `Release` workflow; this page covers what is specific to ArchGate: the version files, what is published where, snapshots and recovery.

## How it works

```
feature branch ──squash──► dev ──Release workflow──► release/X.Y.Z ──merge commit──► main
                                                                                       │
            back-merge/vX.Y.Z into dev ◄── publish.yml ◄── tag vX.Y.Z + GitHub Release ◄┘
```

- Work lands on `dev` through squash-merged pull requests. `main` holds the last release and changes only through release pull requests (and their hotfixes).
- Commits follow [Conventional Commits](https://www.conventionalcommits.org/). The `Release` workflow reads the commit types to choose the next version: `fix` bumps the patch, `feat` the minor, a breaking change (`!` or a `BREAKING CHANGE` footer) the major; while the version is `0.x`, a breaking change bumps the minor. `feat`, `fix`, `deps`, `perf`, `refactor`, `revert` and `chore` appear in the changelog, and each of them bumps at least the patch: routine template and dependency updates (`chore`, `deps`) also produce a release.
- The release commit `chore(release): X.Y.Z` on `release/X.Y.Z` writes the new `CHANGELOG.md` section and the version files: `version.txt`, and the snippets of `README.md` and `docs/configuration.md` that sit between `<!-- x-release-please-start-version -->` and `<!-- x-release-please-end -->`. Wrap a new snippet that names the ArchGate version the same way. The marker names are kept from the previous tooling; the release engine reads the same markers.
- `version.txt` holds the last released version on `main`, and on `dev` once the back-merge is in. A release build (`-Prelease=true`) uses it as is; every other build has the fixed version `dev-SNAPSHOT`.

## Normal release

1. Run the `Release` workflow from `dev` (`gh workflow run release.yml --ref dev -f bump=auto`). Use `dry-run: true` first to see the version and the notes in the job summary without changing anything.
2. It pushes `release/X.Y.Z` and opens the pull request `Release X.Y.Z` into `main`. Review the notes; when `Release guard` and the required checks are green, merge it with a **merge commit**.
3. The push to `main` tags the merge commit `vX.Y.Z` and creates the GitHub Release.
4. The same run calls [`publish.yml`](../.github/workflows/publish.yml) with the version, the tag and the tagged commit. It:
   1. checks that the version is `X.Y.Z`, that the tag is `vX.Y.Z` and points at the checked-out commit, that this commit is on `main`, and that `version.txt` holds the version;
   2. checks that every secret it needs is set and names the missing ones;
   3. checks that Gradle, invoked with `-Prelease=true` as the upload is, would publish exactly that version;
   4. builds the release (`build -PfixtureTools=gradle -Prelease=true`: the end-to-end test runs only its Gradle half, since CI already ran the Maven half and the comparison on the release pull request);
   5. runs `publishAndReleaseToMavenCentral` for all artifacts, signed, and waits until Central reports the deployment as published (up to an hour, set by `SONATYPE_CLOSE_TIMEOUT_SECONDS`; the plugin default of 15 minutes is often too short);
   6. only then runs `publishPlugins` to the Gradle Plugin Portal, so the Portal never points at artifacts that are not on Central yet.
5. Only when publication succeeded does the run open `back-merge/vX.Y.Z` into `dev`, which merges by itself. The next release can be cut once it has merged.

A release build refuses to publish without the signing key and stops with a message that names the missing `signingInMemoryKey` property; an empty value counts as missing.

Fixing something before the release is out, cancelling a release and hotfixing a released version are described in [ci-kit.md](ci-kit.md#fix-before-release).

## Snapshots

After every green `Validate` run for a push to `dev`, `publish.yml` uploads that commit as `dev-SNAPSHOT` to the Maven Central snapshot repository. It publishes nothing, and says why in a notice, when `Validate` failed, ran for a pull request, another branch or another repository, or built a commit that is no longer the tip of `dev`; the tip is checked again right before the upload, since the run may have waited behind another snapshot. Before uploading, it also checks that Gradle would publish `dev-SNAPSHOT`. Snapshots go to Maven Central only: the Gradle Plugin Portal takes no snapshots, so the Gradle plugin snapshot is resolved from the same Maven repository. Snapshots never create tags or GitHub Releases, and a snapshot and a release never wait for or cancel each other. Snapshots queue one at a time, and a newer waiting snapshot replaces an older waiting one.

Every artifact is published as `dev.quokkify.archgate:<artifact>:dev-SNAPSHOT`. Snapshots are not on Maven Central itself; add the snapshot repository:

```xml
<repositories>
  <repository>
    <id>central-snapshots</id>
    <url>https://central.sonatype.com/repository/maven-snapshots/</url>
    <releases><enabled>false</enabled></releases>
    <snapshots><enabled>true</enabled></snapshots>
  </repository>
</repositories>
<pluginRepositories>
  <pluginRepository>
    <id>central-snapshots</id>
    <url>https://central.sonatype.com/repository/maven-snapshots/</url>
    <releases><enabled>false</enabled></releases>
    <snapshots><enabled>true</enabled></snapshots>
  </pluginRepository>
</pluginRepositories>
```

```kotlin
// settings.gradle.kts
pluginManagement {
    repositories {
        gradlePluginPortal()
        maven("https://central.sonatype.com/repository/maven-snapshots/") {
            mavenContent { snapshotsOnly() }
        }
    }
}

// build.gradle.kts
plugins {
    id("dev.quokkify.archgate") version "dev-SNAPSHOT"
}

repositories {
    mavenCentral()
    maven("https://central.sonatype.com/repository/maven-snapshots/") {
        mavenContent { snapshotsOnly() }
    }
}
```

`dev-SNAPSHOT` jars stamp `Archgate-Api-Version: dev-SNAPSHOT`, which counts as newer than every release ([ADR 0002](adr/0002-api-version-manifest.md)): a rule library built against a snapshot needs a snapshot plugin.

To try a change that is not on `dev` yet, publish it to your local Maven repository with `./gradlew publishToMavenLocal` and depend on `dev-SNAPSHOT`.

## Rolling back a bad release

Treat a published version as immutable. Never redeploy, delete or re-tag `X.Y.Z`: consumers and their caches may already hold it. You **roll forward** instead.

| Goal | What to do |
|---|---|
| Unblock consumers right now | They pin the previous version, for example `1.4.1`. |
| Withdraw the change | Merge a `fix:` commit that reverts it into `dev` and release; if `dev` holds work that must not ship yet, hotfix from `main` as [ci-kit.md](ci-kit.md#hotfix) describes. Consumers move to `1.4.3`. |

Do not move or reuse a tag. If a release never published because `publish.yml` failed after the tag was created, publish the same tag (see the next section); do not create a new tag for the same version.

## When publishing fails

Neither Maven Central nor the Gradle Plugin Portal accepts the same version twice, so recovery depends on how far the run got. When the `publish` job fails, the Release run skips the back-merge.

**Maven Central does not have `X.Y.Z`** (the run failed in the identity check, the secrets check, the Gradle version check, the build, or `publishAndReleaseToMavenCentral` before Central published the deployment; check the Central Portal when unsure):

- Fix the cause outside the code (credentials, signing key, namespace, a transient error), then open the failed Release run and choose **Re-run failed jobs**. Publication runs again, then the back-merge.
- If the cause is in the code at the tag, `X.Y.Z` can never be published: abandon it and release the next patch with the fix. The back-merge of `X.Y.Z` is still needed; do it by hand as below.

**Maven Central has `X.Y.Z`** (the Plugin Portal step failed, or the job timed out while Central was publishing the deployment):

1. Do not re-run the Release run: it would upload `X.Y.Z` to Central again, which Central rejects.
2. Fix the Plugin Portal credentials if they caused the failure, then run `Publish` by hand from `dev` with the tag and `plugin-portal-only` checked:

   ```bash
   gh workflow run publish.yml --ref dev -f tag=vX.Y.Z -f plugin-portal-only=true
   ```

   If the Plugin Portal already has `X.Y.Z`, skip this step.
3. Do the back-merge by hand, as the "When a job fails" table of [ci-kit.md](ci-kit.md#when-a-job-fails) describes for a pending back-merge: create `back-merge/vX.Y.Z` at `origin/main` with an empty commit `chore(release): back-merge X.Y.Z`, push it, open its pull request into `dev` and merge it with a merge commit.

A manual run of `Publish` with a tag and without `plugin-portal-only` publishes to Central and the Plugin Portal, as a release run does; use it only for a tag that neither has.

## Prerequisites (one-time, owner actions)

- Verify the `dev.quokkify` namespace in the Central Portal (DNS TXT record) and enable snapshots for it (**Namespaces** → **Enable SNAPSHOTs**); otherwise the snapshot upload is rejected. Both are done for `dev.quokkify`.
- Create a Gradle Plugin Portal API key.
- The Central Portal token (`MAVEN_CENTRAL_USERNAME`, `MAVEN_CENTRAL_PASSWORD`) and the GPG signing key and passphrase (`SIGNING_IN_MEMORY_KEY`, `SIGNING_IN_MEMORY_KEY_PASSWORD`, and `SIGNING_IN_MEMORY_KEY_ID` when the key is a subkey) are organization secrets shared with this repository. The Plugin Portal key and secret (`GRADLE_PUBLISH_KEY`, `GRADLE_PUBLISH_SECRET`) are secrets of the `release` environment; an environment secret overrides an organization secret of the same name. The Release workflow passes them to `publish.yml` with `secrets: inherit`.
- Restrict the deployment branches of the `release` environment to `dev` and `main`: release runs deploy from `main`, snapshots and manual runs from `dev`. Without that restriction, a workflow started from any branch can read the environment's secrets. Do not add required reviewers to it: every snapshot runs in the same environment and would wait for approval.
- The `Release` workflow's GitHub App, branches and rulesets are described in the one-time setup of [ci-kit.md](ci-kit.md#one-time-setup).
