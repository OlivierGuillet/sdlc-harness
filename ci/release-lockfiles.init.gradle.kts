// Gradle init script: adds the task writeReleaseLockfile to every module. With --write-locks, it lists
// the direct and transitive dependencies of the release application, for OSV-Scanner:
//
//   ./gradlew --no-configuration-cache -I release-lockfiles.init.gradle.kts writeReleaseLockfile --write-locks
//
// The environment variable RELEASE_LOCKFILES gives the directory of the lock files, one directory per
// module. Without it, they are written in the modules.

import org.gradle.api.artifacts.result.UnresolvedDependencyResult

val lockfiles: String? = System.getenv("RELEASE_LOCKFILES")

// With product flavors, the names are for example freeReleaseRuntimeClasspath.
fun isReleaseClasspath(name: String) = name == "releaseRuntimeClasspath" || name.endsWith("ReleaseRuntimeClasspath")

allprojects {
    if (lockfiles != null) {
        dependencyLocking.lockFile.set(File(lockfiles + path.replace(':', '/'), "gradle.lockfile"))
    }
    configurations.matching { isReleaseClasspath(it.name) }.configureEach {
        resolutionStrategy.activateDependencyLocking()
    }
    tasks.register("writeReleaseLockfile") {
        notCompatibleWithConfigurationCache("Resolves configurations to write their lock file.")
        doLast {
            configurations.filter { isReleaseClasspath(it.name) }.forEach { configuration ->
                val unresolved = configuration.incoming.resolutionResult.allDependencies
                    .filterIsInstance<UnresolvedDependencyResult>()
                // Gradle would leave them out of the lock file without an error.
                check(unresolved.isEmpty()) { "Not resolved in $path: ${unresolved.map { it.attempted }.distinct()}" }
            }
        }
    }
}
