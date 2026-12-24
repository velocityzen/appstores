import FP
import Foundation

extension AppStoreConnect {
    /// The versions on the App Store or on their way there, by platform, older first.
    public func versions(of app: StoreApp) async -> Result<[AppVersion], StoreError> {
        await client.document(
            "v1/apps/\(app.id)/appStoreVersions",
            [
                "fields[appStoreVersions]":
                    "platform,versionString,appVersionState,createdDate,appStoreVersionPhasedRelease",
                "fields[appStoreVersionPhasedReleases]": "phasedReleaseState,currentDayNumber",
                "include": "appStoreVersionPhasedRelease",
                "limit": "50",
            ],
            as: [Resource<VersionAttributes>].self
        )
        .map { document in
            let releases = document.included("appStoreVersionPhasedReleases")
            return document.data.map { version in
                AppVersion(
                    version,
                    phasedRelease: version.related("appStoreVersionPhasedRelease")
                        .flatMap { releases[$0] }
                )
            }
            .current
        }
    }

    /// The latest builds, newest first.
    public func builds(of app: StoreApp) async -> Result<[Build], StoreError> {
        await client.document(
            "v1/builds",
            [
                "filter[app]": app.id,
                "fields[builds]": "version,uploadedDate,processingState,expired,preReleaseVersion",
                "fields[preReleaseVersions]": "version,platform",
                "include": "preReleaseVersion",
                "sort": "-uploadedDate",
                "limit": "50",
            ],
            as: [Resource<BuildAttributes>].self
        )
        .map { document in
            let versions = document.included("preReleaseVersions")
            return document.data.map { build in
                Build(build, of: build.related("preReleaseVersion").flatMap { versions[$0] })
            }
        }
    }
}

struct VersionAttributes: Decodable {
    let platform: Platform
    let versionString: String
    let appVersionState: VersionState?
    let createdDate: Date?
}

struct BuildAttributes: Decodable {
    let version: String?
    let uploadedDate: Date?
    let processingState: String?
    let expired: Bool?
}

extension AppVersion {
    init(
        _ resource: Resource<VersionAttributes>,
        phasedRelease: IncludedResource.Attributes?
    ) {
        self.init(
            id: resource.id,
            platform: resource.attributes.platform,
            number: resource.attributes.versionString,
            state: resource.attributes.appVersionState ?? VersionState(rawValue: "UNKNOWN"),
            createdAt: resource.attributes.createdDate,
            phasedRelease: phasedRelease.flatMap { release in
                release.phasedReleaseState.flatMap(PhasedRelease.State.init)
                    .map { PhasedRelease(state: $0, day: release.currentDayNumber) }
            }
        )
    }
}

extension Build {
    init(_ resource: Resource<BuildAttributes>, of version: IncludedResource.Attributes?) {
        self.init(
            id: resource.id,
            version: version?.version,
            number: resource.attributes.version ?? "?",
            platform: version?.platform,
            processing: resource.attributes.processingState.flatMap(Processing.init),
            uploadedAt: resource.attributes.uploadedDate,
            expired: resource.attributes.expired ?? false
        )
    }
}
