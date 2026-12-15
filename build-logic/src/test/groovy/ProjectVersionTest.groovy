import org.testng.annotations.Test

import static org.assertj.core.api.Assertions.assertThat

class ProjectVersionTest {

    @Test
    void releaseBuildUsesTheReleasedVersion() {
        assertThat(ArchgateVersions.projectVersion('0.4.0', true)).isEqualTo('0.4.0')
    }

    @Test
    void otherBuildsUseTheFixedSnapshotVersion() {
        assertThat(ArchgateVersions.projectVersion('0.4.0', false)).isEqualTo('dev-SNAPSHOT')
    }

    @Test
    void snapshotVersionIsStampedAsDev() {
        assertThat(ArchgateVersions.apiVersionStamp(ArchgateVersions.projectVersion('0.4.0', false)))
                .isEqualTo('dev-SNAPSHOT')
    }
}
