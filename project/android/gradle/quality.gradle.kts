import com.diffplug.gradle.spotless.SpotlessExtension
import com.diffplug.gradle.spotless.SpotlessPlugin

// Formatting, Android Lint, detekt and coverage for every module. "copier update" keeps this file up to date,
// which is why it holds the versions of its own tools.

buildscript {
    repositories {
        mavenCentral()
    }
    dependencies {
        classpath("com.diffplug.spotless:spotless-plugin-gradle:8.12.0")
    }
}

val ktlintVersion = "1.8.0"
val detektVersion = "2.0.0-alpha.8"

// Spotless leaves out the build directories of the modules by itself. The first two patterns are for
// buildSrc and included builds. "**/build/**" would also hide a package named "build".
val excluded = listOf("*/build/**", "*/*/build/**", "**/.gradle/**", ".claude/**", ".worktrees/**")

apply<SpotlessPlugin>()

configure<SpotlessExtension> {
    kotlin {
        target("**/*.kt")
        targetExclude(excluded)
        ktlint(ktlintVersion)
    }
    kotlinGradle {
        target("**/*.kts")
        targetExclude(excluded)
        ktlint(ktlintVersion)
    }
}

/**
 * Command line of detekt, with the classpath it needs to know the types of the code. Sonar reads the report,
 * and only finds the files when their paths start from the root of the project.
 */
abstract class DetektArguments : CommandLineArgumentProvider {
    @get:InputFiles
    abstract val sources: ConfigurableFileCollection

    @get:Classpath
    abstract val libraries: ConfigurableFileCollection

    @get:InputFile
    abstract val config: RegularFileProperty

    @get:Internal
    abstract val root: DirectoryProperty

    @get:OutputFile
    abstract val report: RegularFileProperty

    override fun asArguments() = listOf(
        "--input",
        sources.files.filter { it.exists() }.joinToString(File.pathSeparator),
        "--build-upon-default-config",
        "--config",
        config.asFile.get().path,
        "--analysis-mode",
        "full",
        "--classpath",
        libraries.files.filter { it.exists() }.joinToString(File.pathSeparator),
        "--base-path",
        root.asFile.get().path,
        "--report",
        "checkstyle:${report.asFile.get().path}",
        "--jvm-target",
        "17"
    )
}

/**
 * Writes the paths of the libraries of a module, one per line: without them, the rules of Sonar that need types find
 * nothing.
 */
abstract class SonarLibraries : DefaultTask() {
    // Not a classpath, which Gradle compares without the paths.
    @get:InputFiles
    abstract val libraries: ConfigurableFileCollection

    @get:OutputFile
    abstract val output: RegularFileProperty

    @TaskAction
    fun write() {
        val paths = libraries.files.filter { it.exists() }.joinToString("") { "${it.path}\n" }
        output.asFile.get().writeText(paths)
    }
}

/** Measures the coverage of the unit tests, only when asked. The release build is the same in both cases. */
fun Project.configureCoverage() {
    if (!providers.gradleProperty("harnessCoverage").isPresent) return
    extensions.getByName("android").withGroovyBuilder {
        getProperty("buildTypes").withGroovyBuilder {
            "getByName"("debug")!!.withGroovyBuilder { setProperty("enableUnitTestCoverage", true) }
        }
    }
    // The Android plugin applies JaCoCo late: set earlier, these values have no effect.
    plugins.withId("jacoco") {
        tasks.withType<Test>().configureEach {
            extensions.configure<JacocoTaskExtension> {
                // Robolectric loads the classes of the application without a location: the coverage would be 0 %.
                isIncludeNoLocationClasses = true
                // The JDK does not let JaCoCo change these classes, which have no location either.
                excludes = listOf("jdk.internal.*")
            }
        }
    }
    // The Android plugin fails without coverage data, and a module without tests would hide the others. When tests
    // ran, their results exist, and the plugin must still fail if the data is missing.
    val testResults = layout.buildDirectory.dir("test-results/testDebugUnitTest")
    tasks.named { it == "createDebugUnitTestCoverageReport" }.configureEach {
        onlyIf("the module has tests") { testResults.get().asFileTree.any() }
    }
}

fun Project.configureLint() {
    extensions.getByName("android").withGroovyBuilder {
        getProperty("lint").withGroovyBuilder {
            // Has no effect in lint.xml.
            setProperty("warningsAsErrors", true)
            setProperty("lintConfig", rootProject.file("lint.xml"))
        }
    }
}

/**
 * Lint reads the code that KSP generates, but the Android plugin does not make it wait for the task that
 * generates the one of the tests. When both run at the same time, lint crashes on a file that is gone.
 */
fun Project.runLintAfterKsp() {
    tasks.named { it.startsWith("lintAnalyze") }.configureEach {
        val component = name.removePrefix("lintAnalyze")
        mustRunAfter(project.tasks.named { it == "ksp${component}Kotlin" })
    }
}

fun Project.registerDetekt() {
    val detektCli = configurations.create("detektCli")
    // Not consumable: Gradle would otherwise offer it to the unit tests instead of the application.
    detektCli.isCanBeConsumed = false
    detektCli.attributes {
        attribute(Usage.USAGE_ATTRIBUTE, objects.named(Usage.JAVA_RUNTIME))
        attribute(Category.CATEGORY_ATTRIBUTE, objects.named(Category.LIBRARY))
        attribute(Bundling.BUNDLING_ATTRIBUTE, objects.named(Bundling.EXTERNAL))
        attribute(
            TargetJvmEnvironment.TARGET_JVM_ENVIRONMENT_ATTRIBUTE,
            objects.named(TargetJvmEnvironment.STANDARD_JVM)
        )
    }
    dependencies.add(detektCli.name, "dev.detekt:detekt-cli:$detektVersion")

    val detektArguments = objects.newInstance<DetektArguments>()
    detektArguments.root = rootProject.layout.projectDirectory
    detektArguments.report = layout.buildDirectory.file("reports/detekt/detekt.xml")
    detektArguments.config = rootProject.layout.projectDirectory.file("config/detekt.yml")
    detektArguments.sources.from("src/main/java", "src/main/kotlin", "src/test/java", "src/test/kotlin")
    val sdk = extensions.getByName("androidComponents").withGroovyBuilder { getProperty("sdkComponents") }
    detektArguments.libraries.from(sdk!!.withGroovyBuilder { getProperty("bootClasspath") })
    detektArguments.libraries.from(
        provider {
            configurations
                .getByName("debugUnitTestCompileClasspath")
                .incoming
                .artifactView {
                    lenient(true)
                    attributes {
                        attribute(Attribute.of("artifactType", String::class.java), "android-classes-jar")
                    }
                }.files
        }
    )

    tasks.register<JavaExec>("detekt") {
        group = "verification"
        description = "Runs detekt with type information on the sources of the debug variant."
        classpath = detektCli
        mainClass = "dev.detekt.cli.Main"
        argumentProviders.add(detektArguments)
        // Gradle would skip a run without error, and hide its warnings, now that there is a report.
        outputs.upToDateWhen { false }
    }

    tasks.register<SonarLibraries>("sonarLibraries") {
        description = "Writes the list of the libraries of the debug variant, for the analysis of Sonar."
        libraries.from(detektArguments.libraries)
        output = layout.buildDirectory.file("sonar/libraries.txt")
    }
}

subprojects {
    listOf("com.android.application", "com.android.library").forEach { plugin ->
        plugins.withId(plugin) {
            configureCoverage()
            configureLint()
            runLintAfterKsp()
            registerDetekt()
        }
    }
}
