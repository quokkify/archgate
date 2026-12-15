# Branch release flow for ArchGate

**Goal:** ArchGate releases through `dev → release/X.Y.Z → main`, publishes each release to Maven Central and the Gradle Plugin Portal from the release run, and publishes `dev-SNAPSHOT` to the Maven Central snapshot repository after every green build of `dev`.

**Spec:** `docs/superpowers/specs/2026-12-07-dev-main-release-flow-design.md` in `quokkify/ci-kit`, section 5.3 "Publish contract for consumers". The consumer reference is the "Releasing" chapter of `docs/ci-kit.md`.

## Constraints

- Repository settings, rulesets and the default branch (`dev`) are already migrated; this change touches files only.
- Rendered files (`.github/workflows/release.yml`, `.ci/modules/release.yml`, `.copier-answers.release.yml`) come from Copier at `v4.6.0`, never from hand edits. Answers: `release_flow: branch`, `release_bump_minor_pre_major: true`, `release_types: [feat, fix, deps, perf, refactor, revert, chore]` (the visible sections of the old Release Please configuration), version files `version.txt` (plain), `README.md` and `docs/configuration.md` (annotated; both carry `x-release-please-start-version` blocks), `release_publish_workflow: .github/workflows/publish.yml`, `release_publish_permissions: {contents: read}`.
- Snapshots go to Maven Central only: the Plugin Portal takes no snapshots. They never create tags or GitHub Releases.

## What changes

1. **Render** the branch flow; `.github/release-please/` is deleted.
2. **`publish.yml`** on the contract. A `resolve` job without secrets derives `channel`, `version`, `tag`, `ref` and `plugin-portal-only`: a release call (detected by `inputs.version`), a manual run with a `vX.Y.Z` tag, or a `workflow_run` of `Validate` that is a green push build of this repository's `dev` whose commit is still the tip of `dev` (anything else ends with a notice and publishes nothing). The `publish` job (`environment: release`, one concurrency group per tag and one for snapshots, never cancelling) checks the identity (tag `v<version>` on the checked-out commit, commit on `main`, `version.txt` equal to the version) and that Gradle would publish exactly that version, then publishes a release to Central and the Plugin Portal, or the snapshot to Central with `publishToMavenCentral`.
3. **Build logic:** builds without `-Prelease=true` have the version `dev-SNAPSHOT` (`ArchgateVersions.projectVersion`), so the API stamp stays `dev-SNAPSHOT` (ADR 0002 unchanged).
4. **Tests:** `ProjectVersionTest` in `build-logic`; `scripts/test-publish-workflow.sh` runs the shell of the resolve and identity steps against a throwaway repository and is part of `check` (`publishWorkflowTest`); root `check` also runs the `build-logic` tests, so both run in the lint job (`check -x test`).
5. **Docs:** `docs/releasing.md` rewritten; `AGENTS.md` rule 8 and the commit rules, `docs/development.md`, `docs/faq.md` updated.

## Verification

- `ci-kit plan --repo .` prints no `CIK-` error; `ci-kit release cut --dry-run` on `dev` shows the next version, its changelog section and the three version files.
- `./gradlew properties` prints `version: dev-SNAPSHOT`, with `-Prelease=true` the content of `version.txt`; jars stamp `Archgate-Api-Version` accordingly.
- `./gradlew -p build-logic test`, `./gradlew publishWorkflowTest denylistHookTest`, `actionlint`.

## After the merge (owner)

1. Snapshots are already enabled for the `dev.quokkify` namespace. Restrict the deployment branches of the `release` environment to `dev` and `main`.
2. The first green `Validate` push run on `dev` publishes `dev-SNAPSHOT`; `dev.quokkify.archgate:archgate-core:dev-SNAPSHOT` resolves from `https://central.sonatype.com/repository/maven-snapshots/`.
3. `ci-kit release doctor --repository quokkify/archgate` is green; a `Release` dry run on `dev` shows the next version.
4. Run `Release` on `dev`, merge `Release X.Y.Z` with a merge commit, then check the tag, the GitHub Release, Maven Central, the Plugin Portal and the back-merge into `dev`.
