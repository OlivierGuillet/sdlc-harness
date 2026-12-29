// Gradle init script: makes every build take the group org.robolectric from Google's mirror of Maven Central
// first. A library that the mirror does not have comes from the repositories of the project, like every other
// group. Maven Central refuses the largest file of Robolectric to some GitHub runners (ADR 0008).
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

// A project may declare its own repositories: Gradle then ignores those of the settings.
afterProject { repositories.takeRobolectricFromTheMirrorFirst() }
