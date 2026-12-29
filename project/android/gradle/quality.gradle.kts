import com.diffplug.gradle.spotless.SpotlessExtension
import com.diffplug.gradle.spotless.SpotlessPlugin

// Formatting, Android Lint and detekt for every module. "copier update" keeps this file up to date,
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

/** Command line of detekt, with the classpath it needs to know the types of the code. */
abstract class DetektArguments : CommandLineArgumentProvider {
    @get:InputFiles
    abstract val sources: ConfigurableFileCollection

    @get:Classpath
    abstract val libraries: ConfigurableFileCollection

    @get:InputFile
    abstract val config: RegularFileProperty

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
        "--jvm-target",
        "17"
    )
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
    }
}

subprojects {
    listOf("com.android.application", "com.android.library").forEach { plugin ->
        plugins.withId(plugin) {
            configureLint()
            runLintAfterKsp()
            registerDetekt()
        }
    }
}
