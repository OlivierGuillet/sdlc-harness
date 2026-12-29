// Gradle init script: takes the group org.robolectric from Google's mirror of Maven Central first. A library that
// the mirror does not have comes from the repositories of the project, like every other group. Maven Central
// refuses the largest file of Robolectric to some GitHub runners (ADR 0008).
//
// It adds the mirror once the settings file, then each build file, has run. Without any error, the mirror is not
// used for repositories declared later, in an "afterEvaluate" of the project or a "settingsEvaluated" of the
// settings file. In a project with its own repositories, the same goes for a configuration resolved while the
// build file runs.
//
// The workflows put it in the directory init.d of the Gradle user home, for scripts that pass no option on.
// The repositories of the plugins do not change.

fun RepositoryHandler.takeRobolectricFromTheMirrorFirst() {
    // Without any repository, the project gets the usual error, or uses those of the settings.
    if (isEmpty()) return
    val mirror = maven {
        name = "RobolectricMirror"
        url = uri("https://maven-central.storage-download.googleapis.com/maven2")
        content { includeGroup("org.robolectric") }
    }
    remove(mirror)
    addFirst(mirror)
}

settingsEvaluated { dependencyResolutionManagement.repositories.takeRobolectricFromTheMirrorFirst() }

// A project may declare its own repositories: with PREFER_PROJECT, the default mode, Gradle then ignores those of
// the settings.
afterProject { repositories.takeRobolectricFromTheMirrorFirst() }
