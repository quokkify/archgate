# AGENTS.md

Working notes for AI agents and new contributors in **archgate** (`quokkify/archgate`).

## What this repository is

ArchGate runs architecture rules as a build gate for Maven and Gradle. This repository *produces* the gate: a backend-neutral API, a build-tool-agnostic engine, three analysis backends (ArchUnit, JavaParser, ClassGraph) with their built-in rules, a Maven plugin, a Gradle plugin and a BOM. It publishes to Maven Central and the Gradle Plugin Portal. There is no application code here: consumers add a plugin to their own build and list rules in their own `META-INF/services` file.

All documentation is English only.

The repository is public. Nothing from a private employer, internal host, registry, ticket tracker or machine path may appear in code, docs, assets, commit messages or history.

## Layout

Gradle project names and artifact ids stay flat (`:core`, `:rules-archunit`, `archgate-core`); directories group them. `engine/` holds the contract and the build-tool-agnostic engine (`api`, `core`). `backends/<name>/` holds one analysis backend as `context/` and `rules/`. `integration/` holds the Maven plugin, the Gradle plugin and the BOM. `testing/` holds the end-to-end and docs tests. The directory of each project is mapped in `settings.gradle`.

## Module map

| Module | Directory | Package | Holds | Hard limits |
|---|---|---|---|---|
| `api` | `engine/api` | `dev.quokkify.archgate.api` | Contract: `ArchitectureRule<C>`, `AnalysisContext`, `ContextProvider<C>`, `ProjectLayout`, `Severity`, `Scope`, `ArchitectureViolation`, `ViolationGroup`, `UnableToVerifyError`, `Environment`, `ExternalDependencyUnavailable`, `RunServices` | No analysis library, no build-tool types, no logging |
| `core` | `engine/core` | `dev.quokkify.archgate.core`, `.core.launch` | `RuleRegistry`, `RegistrationCheck`, `SimpleProjectLayout`, `ApiCompatibilityCheck` (with `ApiVersion`, `ApiVersionManifest`), `ContextResolver`, `GateRunner` (one virtual thread per rule), `FailOn`, `GateResult`, `RuleOutcome`, `ReportFormatter`, `ReportStyle`, `RootPackage`, `GateLauncher`, `LaunchRequest`, `GateFailure`, `ModuleDirs`, `ReportSink`, `ExternalPolicy`, `VariableEnvironment`, `GateRunServices`, `ExternalSkip`, `VariableLookup` (in `.core.launch`) | Build-tool agnostic and analysis-library free. Depends on `api` only |
| `context-archunit` | `backends/archunit/context` | `dev.quokkify.archgate.context.archunit` | `ArchUnitContext` (`main()`, `test()`, `all()`, `layout()`), `ArchUnitContexts`, `DirectoryArchUnitContext`, `ArchUnitContextProvider`; helpers `ArchRuleChecks`, `GeneratedCode` in `.support` | Depends on `api` and ArchUnit |
| `context-javaparser` | `backends/javaparser/context` | `dev.quokkify.archgate.context.javaparser` | `JavaParserContext` (`compilationUnits(Scope)`, `relativePath`), `DirectoryJavaParserContext`, `JavaParserContextProvider` | Depends on `api` and JavaParser; built from source directories |
| `context-classgraph` | `backends/classgraph/context` | `dev.quokkify.archgate.context.classgraph` | `ClassGraphContext` (`scan(Scope)`, `layout()`; `AutoCloseable`), `DirectoryClassGraphContext`, `ClassGraphContextProvider` | Depends on `api` and ClassGraph |
| `rules-archunit` | `backends/archunit/rules` | `dev.quokkify.archgate.rules.archunit` | The 14 ArchUnit rules | Ships **no** `META-INF/services` rule file. Every rule has a public no-arg constructor with defaults; parameterised ones add a `protected` constructor |
| `cases-archunit` | `backends/archunit/cases` | `dev.quokkify.archgate.cases.archunit` | Backend-neutral core of the rules that check `@TmsLink` case ids against a test-management system: interface `CaseService` (implemented once per system), `CaseQuery`, `CaseIndex`, `AutomationType`, `CaseServiceUnavailableException`, abstract `CaseExistsRule` and `CaseAutomatedRule`; package-private `CaseLoad` (one shared load per run and mode), `LinkedCases`, `ChangedFiles`, `CaseLines` and copies of `TestMethods`/`TmsLinks` | A library, not a `rules-*` module, so `rules-archunit-<system>` modules may depend on it. Ships no services file and only abstract rules; no logging. Allure and TestNG annotations are matched by name |
| `rules-archunit-tms` | `backends/archunit/rules-tms` | `dev.quokkify.archgate.rules.archunit.tms` | `TmsLinkRequiredRule`, `TmsLinkUniqueRule`, `TmsLinkFormatRule`, abstract `RequiredTestAnnotationRule` (+ `RequiredAnnotation`) for TestNG with Allure `@TmsLink`; package-private helpers `TestMethods`, `TmsLinks`, `TestExclusions` | Same as `rules-archunit`. TestNG and Allure annotations are matched by name only: no compile dependency on them |
| `rules-archunit-api` | `backends/archunit/rules-api` | `dev.quokkify.archgate.rules.archunit.api` | `JsonTreeUsageRule`, abstract `LayerBoundaryRule`; package-private `JacksonTreeUsageCondition` | Same as `rules-archunit`. Jackson types are matched by name only: no compile dependency on Jackson (it is a test-only dependency for the fixtures) |
| `rules-archunit-testrail` | `backends/archunit/rules-testrail` | `dev.quokkify.archgate.rules.archunit.testrail` | `TestRailCaseExistsRule`, `TestRailCaseAutomatedRule`; package-private `TestRailCaseService`, `IndexLoader` (concurrent, budgeted index load), `TestRailClient` on `java.net.http` with its own `Json` reader, `TestRailConnection` and the response records | Depends on `cases-archunit` only. No Jackson or HTTP library; no default URL or project. Ships no services file; no logging |
| `rules-archunit-testplanit` | `backends/archunit/rules-testplanit` | `dev.quokkify.archgate.rules.archunit.testplanit` | `TestPlanItCaseExistsRule`, `TestPlanItCaseAutomatedRule`; package-private `TestPlanItCaseService`, `CaseLookup` (project check, then cases in chunks), `TestPlanItClient` on `java.net.http` with its own copy of the `Json` reader, `TestPlanItConnection`; opt-in live test `TestPlanItLiveIT` (task `testplanitIntegrationTest`, Docker) | Depends on `cases-archunit` only. No Jackson or HTTP library; no default URL or project. Ships no services file; no logging. The live test never runs in `test` or `build` |
| `rules-javaparser` | `backends/javaparser/rules` | `dev.quokkify.archgate.rules.javaparser` | `NoWildcardImportsRule` | Same |
| `rules-classgraph` | `backends/classgraph/rules` | `dev.quokkify.archgate.rules.classgraph` | `ServiceFileConsistencyRule` | Same |
| `maven-plugin` | `integration/maven-plugin` | `dev.quokkify.archgate.maven` | Goal `check` in `verify` (`CheckMojo`), `ModuleSelection`, `MainDir` | Thin adapter over core. Built with `org.gradlex.maven-plugin-development` |
| `gradle-plugin` | `integration/gradle-plugin` | `dev.quokkify.archgate.gradle` | Plugin id `dev.quokkify.archgate`, task `archgateCheck` (`ArchgateCheckTask`), `ArchgatePlugin`, `ArchgateExtension`, `ArchgateElements`, `ExistingDirectories`, `FailureMessage`, `GateWorkParameters`, `GateWorkAction` | Thin adapter over core; configuration-cache safe |
| `bom` | `integration/bom` | — | `java-platform` over every published artifact | No sources |
| `testing` | `testing` | `dev.quokkify.archgate.testing` (support), `….testing.e2e` (end-to-end) | Shared fixtures in `testing/fixtures/`, fixture model, generators of `build.gradle` and `pom.xml`, runners `MavenRun` (with `Outcome`) and `GradleRun`, `FixtureTools`; `FixtureEndToEndTest` runs every fixture once under Maven and once under Gradle and compares the reports or, for `unableToVerify` runs, the message; `CachingFunctionalTest`, `ArchgateElementsFunctionalTest`, `DocsLinkTest`, `BomCompletenessTest`; TestNG and q4j test setup, `ScenarioLog` (per-run log files, Allure steps) | Tests only, not published |
| `build-logic` | `build-logic` | — | Convention plugins `archgate.root` (root group and version, `publishToItRepo` and `cleanItRepo`, `denylistHookTest`), `archgate.java-conventions` (for every `rules-*` and `cases-*` module it also runs `test` after `jar` and passes the jar's path as the `archgate.rulesJar` system property, read by `NoServicesFileShippedTest`), `archgate.publish-conventions` (including the `it` repository), `ArchgateVersions` | |

Dependency direction: `rules-X → api, context-X`; `cases-archunit → context-archunit`; `rules-archunit-<system> → cases-archunit` for a test-management backend; `context-X → api, library X`; `core → api`; `plugins → core`. **Nothing depends on a `rules-*` module** (tests excepted). Test source sets of `context-*`, `cases-*` and `rules-*` may depend on `core`.

`testing/fixtures/<scenario>/` holds shared scenarios (sources, services file, `fixture.properties`, `expected.properties`) used by the end-to-end test.

`.ci/` and `.copier-answers*.yml` belong to the ci-kit toolkit; change answers with `copier update --data <question>=<value>` (see `docs/ci-kit.md`) and toolkit files in ci-kit, not by hand. `docs/specs/` holds an approved design only until the work it describes is merged; then the spec is deleted and any lasting decision goes into an ADR.

## Contracts you must not break

1. **Opt-in registration.** A rule runs only if the consumer lists it in `src/test/resources/META-INF/services/dev.quokkify.archgate.api.ArchitectureRule`. No `rules-*` module ships that file, ever. The only services files a published module may contain are the `ContextProvider` registrations of the `context-*` modules. `RuleRegistry` and `RegistrationCheck` enforce this, including nested `public static` rule classes (binary name `Outer$Inner`).
2. **Fail closed.** `UnableToVerifyError extends Error` always fails the build, whatever `failOn` is: an empty or missing class view (a rule over several scopes skips an empty one through `scopesToCheck` and fails only when all are empty, with the skip shown on its report line; [ADR 0008](docs/adr/0008-partial-scope-check.md)), an unbuilt selected module, a selected Maven module left out of the run by `-pl` or `-rf` ([ADR 0011](docs/adr/0011-maven-partial-reactor-fails-closed.md)), a missing context provider, a registration problem, a rule throwing anything that is not a finding, or an external rule that cannot run in CI (missing variables, or a service that does not answer unless `archgate.ci.serviceUnavailable=skip`). Never turn an unable-to-verify into a pass, and never swallow it.
3. **Two ways to report a finding.** `ArchitectureViolation` (usually via `checkViolations`, or `checkViolationGroups` to list findings by reason) or an `AssertionError`. Nothing else.
4. **`api` and `core` stay light.** `api` has no analysis library. `core` has no analysis library and no build-tool types (`RegistrationCheck` uses plain reflection). No logging framework anywhere in `api`, `core`, `context-*`, `cases-*` or `rules-*`; only the plugins log, through their build tool.
5. **Backends stay separate.** A rule depends on `api` and its own `context-*` module. A context module is the only place that touches its analysis library on behalf of rules.
6. **Maven floor 3.9.0.** `maven-core` and `maven-plugin-api` are pinned to 3.9.0 `compileOnly` on purpose. The generator writes no `<requiredMavenVersion>`, so `integration/maven-plugin/build.gradle` patches the descriptor and `PluginDescriptorTest` fails if the minimum disappears or moves. Raise the floor only deliberately ([ADR 0005](docs/adr/0005-gradle-build-for-maven-plugin.md)).
7. **Gradle 9.7.1+.** The Gradle plugin is configuration-cache safe: no `Project` access at execution time, everything flows through `Provider` and `FileCollection`. The task declares its inputs and two output files, the report and the state file, so it stays incremental; it is not build-cached, and a run in which a rule obtained the environment or was skipped is never `UP-TO-DATE` ([ADR 0009](docs/adr/0009-archgate-check-not-build-cached.md)).
8. **No version is hand-bumped.** `version.txt` holds the last released version; `-Prelease=true` uses it as is, and every other build has the fixed version `dev-SNAPSHOT`. The `Release` workflow owns `version.txt`, the `x-release-please` version blocks of `README.md` and `docs/configuration.md`, and the changelog: its release commit on `release/X.Y.Z` rewrites them. Never commit a "bump version" change.
9. **The report text is an output contract.** Maven and Gradle must print the same text for the same fixture; the end-to-end test compares them and `expected.properties` asserts substrings. Change `ReportFormatter` or an error message only together with the affected expectations. Pinned strings include `Missing A, B. Pass them as -DNAME=value or as environment variables.`, `External rules are switched off by archgate.offline=true.`, `Skipped because this is not a CI run (<source>); in CI this fails the build.`, `Skipped in CI because the service is unavailable (archgate.ci.serviceUnavailable=skip); the rule checked nothing.`, `Rule '<name>' cannot run in CI (<source>): <message>`, `archgate.offline=true is ignored in CI (<source>); external rules run.`, `Unknown archgate.ci.serviceUnavailable value '<v>'. Use fail or skip.` the `, N skipped` verdict suffix, the `Shared: <name> <ms> ms` line after `Model build:`, and grouped findings printed as `Violations (N) "<title>":`.
10. **Messages are project-neutral and actionable.** No consumer-specific names in code or rule text. Say what to do next (for example which line to add to the services file, which `archgate-context-*` artifact to add).
11. **Rules are configured by subclassing, never by build-file settings.** Parameters go into the `protected` constructor, severity via `severity()`. There is no per-rule configuration in a build file.
12. **Class and source directories come from the build tool** (Maven reactor, Gradle task inputs), never from relative paths or convention guessing. Gradle multi-module is explicit: `modules(...)`, every module applies the plugin ([ADR 0004](docs/adr/0004-gradle-explicit-modules.md)).
13. **Rule jars declare the API they need.** `api`, `cases-archunit` and every `rules-*` jar stamp `Archgate-Api-Version` (the release version, or `dev-SNAPSHOT` for every other build) from `archgate.java-conventions`. `RuleRegistry` runs `ApiCompatibilityCheck` before instantiating any rule. Never drop the stamp ([ADR 0002](docs/adr/0002-api-version-manifest.md)).
14. **Public repository hygiene.** The local pre-push hook greps the tree and the pushed commits against a private denylist. Never commit the denylist, and never name what it holds in a file, commit message or PR text.
15. **Skipped is a third outcome.** Only `ExternalDependencyUnavailable` produces `[SKIP]`. It skips a rule outside CI; in CI it fails the build, except that `archgate.ci.serviceUnavailable=skip` lets a `SERVICE_UNAVAILABLE` signal skip. A skipped rule never fails the gate and is never counted as a pass; the verdict line says `N skipped` and the report is logged at WARNING at least. `archgate.ci`, `archgate.offline` and `archgate.ci.serviceUnavailable` are properties only, parsed when the gate starts; Gradle also reads them as `-P` properties, ahead of `-D`.

## Where a change goes

| Change | Touch |
|---|---|
| New built-in rule | `backends/<backend>/rules[-<group>]/src/main/java/.../XRule.java` + fixtures under `backends/<backend>/rules[-<group>]/src/test/java/archfixtures/<area>/` + `XRuleTest` + `docs/rules/x-rule.md` + a row in the README rule table |
| New test-management backend | A `rules-archunit-<system>` module on `cases-archunit`: a `CaseService` implementation plus concrete subclasses of `CaseExistsRule` and `CaseAutomatedRule` with public no-arg constructors; `settings.gradle`, the `bom`, rule pages and README rows. Behaviour shared by every system goes into `cases-archunit` |
| New analysis backend | `backends/<name>/context` and `backends/<name>/rules` modules (projects `:context-<name>`, `:rules-<name>`), a `ContextProvider` services file in the context module, `settings.gradle`, the `bom`, README tables, an ADR if the contract changes |
| New plugin parameter | `CheckMojo` `@Parameter` and `ArchgateExtension`/`ArchgatePlugin`, a row in `docs/configuration.md`, a fixture for the behaviour, `PluginDescriptorTest` if the minimum Maven or descriptor changes |
| Behaviour of the API or helpers | `api` or `context-*`; grep all callers (`rules-*`, plugin tests, README snippets) before changing signatures |
| New end-to-end scenario | `testing/fixtures/<name>/`; picked up by `FixtureEndToEndTest` |
| Release or CI logic | `.github/workflows/*`, `docs/releasing.md` |
| Dependency versions | `gradle/libs.versions.toml` only; the catalog contains only what the project uses |

## Build and verify

JDK 21 is required (toolchain and `--release 21`). Always use `./gradlew`.

```sh
./gradlew build                                   # everything: unit tests, end-to-end test, Spotless, Checkstyle, JaCoCo, docs checks
./gradlew spotlessApply                           # fix formatting
./gradlew :api:test                               # one module
./gradlew :testing:test                           # every fixture under Maven and Gradle, reports compared
./gradlew :testing:test -PfixtureTools=gradle     # fixtures under one tool only (gradle or maven); plugin caching and archgateElements tests always use TestKit
./gradlew publishToItRepo                         # publish every module to build/it-repo
```

`:testing:test` depends on `publishToItRepo`, so it tests freshly built artifacts. Details: [docs/development.md](docs/development.md).

## Testing conventions

- TestNG with q4j and AssertJ ([ADR 0006](docs/adr/0006-testng-q4j-test-suite.md)). Methods run in parallel on one shared instance, so keep no mutable instance state; mark a method that touches shared process or cache state `@SingleThread`. Per-run logs of the end-to-end test are in `testing/build/test-logs`. CI runs one test job per Gradle project; a new project with tests must be added to `test_modules` in `.copier-answers.java.yml` ([ADR 0007](docs/adr/0007-per-module-test-jobs.md)). Every pull request gets an Allure report built from each module's `build/allure-results` ([docs/development.md](docs/development.md#allure-report)). No mocking framework for class loaders: use real jars (`core`'s `RuleJars`) and real class directories.
- Rule tests are fixture-driven: put the violating and allowed shapes in `backends/<backend>/rules/src/test/java/archfixtures/<area>/`, import them with the backend, and assert on violation details plus `scopes()` and `severity()`. `FixtureContexts` builds a real context for a rule test.
- Module-level test resources encode services-file cases. Add a directory instead of mocking a class loader.
- Test the behaviour a consumer can see: violation detection, thresholds, registration failures, report lines, empty-view failures. Skip tests that only restate wiring or constants.
- A user-visible bug gets a regression fixture or test that reproduces the failure and is labelled as a regression guard.
- JaCoCo requires 80 % line coverage in `api`, `core`, `context-*`, `cases-*` and `rules-*`.

## Repository hygiene

- Gitignored, never commit: `build/`, `.gradle/`, `.idea/`, IDE metadata, `.omc/`. `.superpowers/` is local agent scratch.
- Commits use Conventional Commits (`feat`, `fix`, `refactor`, `docs`, `test`, `chore`, `perf`, `ci`). Work lands on `dev` through squash-merged pull requests from a dedicated branch; `main` changes only through release pull requests ([docs/releasing.md](docs/releasing.md)).
- The `Release` workflow reads the commit types to choose versions, so use them accurately; a breaking change needs `!` or a `BREAKING CHANGE` footer.

## Style

- Java 21, formatted by Spotless with palantir-java-format. Run `./gradlew spotlessApply` and re-check that the edit landed.
- Checkstyle (`config/checkstyle/checkstyle.xml`) covers imports, braces, `equals`/`hashCode`, final and utility classes and tabs. Formatting is Spotless's job.
- `Objects.isNull(x)` / `Objects.nonNull(x)` instead of `== null` / `!= null`.
- Comments only where intent is not obvious from the code. No Javadoc for the linter's sake.
- Warnings fail the build: `compileJava` runs with `-Xlint:all -Werror`, and javadoc with `-Werror` but without doclint's `missing` group. Fix the warning; suppress only on the narrowest element when the code is intentional, like the deprecated-API fixtures.
- Prefer small final classes with private constructors for stateless helpers, records for result rows, and text blocks for multi-line user-facing messages.

## Documentation obligations

A change that alters user-visible behaviour is not done until its docs match:

| Changed | Update |
|---|---|
| A rule, its severity or its parameters | `docs/rules/<rule>.md`, README rule table |
| Plugin parameters, thresholds, multi-module setup, report format | `docs/configuration.md`, and the README example output if it changed |
| Build, tests, local commands, the pre-push hook | `docs/development.md` |
| Release flow | `docs/releasing.md` |
| Questions users will ask | `docs/faq.md` |
| A decision that changes a contract | a new ADR in `docs/adr/` (Context / Decision / Consequences), superseding the old one if needed |

`DocsLinkTest` fails the build when a relative link breaks, a README table names a rule that does not exist, or the table omits an implemented rule.

Each rule page follows the same shape: title, `FQCN · SEVERITY · scopes` (the two JavaParser/ClassGraph pages add the backend), why it matters, a violation and fix example, a **Register** block with the class name, a **Configure** block (subclassing, or why there is nothing to configure), and a link back to the README table.

## Definition of done

1. `./gradlew build` is green.
2. New or changed consumer-visible behaviour is exercised: a rule test with fixtures, or a shared fixture for plugin-level behaviour.
3. Messages stay project-neutral and actionable; report or message changes update the expectations.
4. The README tables agree with the code.
5. No hand-bumped version, no build output and no scratch directory added to git, and the denylist check prints nothing.
