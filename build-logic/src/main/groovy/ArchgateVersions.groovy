class ArchgateVersions {

    static final String DEV_STAMP = 'dev-SNAPSHOT'

    static String projectVersion(String releasedVersion, boolean release) {
        release ? releasedVersion : DEV_STAMP
    }

    static String apiVersionStamp(String version) {
        version.endsWith('-SNAPSHOT') ? DEV_STAMP : version
    }
}
