import Foundation

public enum DockerState: Sendable, Equatable {
    case notInstalled, stopped, running
}

public struct DockerReport: Sendable {
    public var state: DockerState
    public var items: [Item] = []
    /// What Docker Desktop's virtual disk takes up on the Mac.
    public var diskSize: Int64 = 0

    public init(state: DockerState, items: [Item] = [], diskSize: Int64 = 0) {
        self.state = state
        self.items = items
        self.diskSize = diskSize
    }
}

public enum Docker {
    public static let diskImage = NSHomeDirectory() + "/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"

    struct Usage: Decodable {
        struct Image: Decodable { var ID, Repository, Tag, Size: String; var Containers: String?; var CreatedSince: String? }
        struct Container: Decodable { var ID, Names, Image, Size, State: String; var Status: String? }
        struct Volume: Decodable { var Name, Links, Size: String; var Labels: String? }
        struct Cache: Decodable { var ID, Size, InUse, Shared: String }
        var Images: [Image]?
        var Containers: [Container]?
        var Volumes: [Volume]?
        var BuildCache: [Cache]?
    }

    public static func report() -> DockerReport {
        var info = stat()
        let disk = stat(diskImage, &info) == 0 ? Int64(info.st_blocks) * 512 : 0
        guard Shell.find("docker") != nil else { return DockerReport(state: .notInstalled, diskSize: disk) }
        guard let data = try? Shell.run("docker", ["system", "df", "-v", "--format", "{{json .}}"], timeout: 60),
              let usage = try? JSONDecoder().decode(Usage.self, from: data) else {
            return DockerReport(state: .stopped, diskSize: disk)
        }
        return DockerReport(state: .running, items: items(from: usage), diskSize: disk)
    }

    public static func items(fromJSON data: Data) throws -> [Item] {
        items(from: try JSONDecoder().decode(Usage.self, from: data))
    }

    static func items(from usage: Usage) -> [Item] {
        var items: [Item] = []
        let cache = (usage.BuildCache ?? []).filter { $0.InUse != "true" && $0.Shared != "true" }.reduce(0) { $0 + bytes($1.Size) }
        if cache > 0 {
            items.append(Item(group: .docker, name: "Build cache", detail: "Your next docker build will be slower, then it’s back",
                              size: cache, rebuilds: true, action: .command("docker", ["builder", "prune", "--all", "--force"]), kind: "Build cache"))
        }
        for image in usage.Images ?? [] where (image.Containers ?? "0") == "0" {
            let untagged = image.Repository == "<none>"
            items.append(Item(group: .docker, name: untagged ? "Untagged image \(shortID(image.ID))" : "\(image.Repository):\(image.Tag)",
                              detail: untagged ? "Left over from an earlier build"
                                  : "Image with no containers. Pull or build it again if you need it",
                              size: bytes(image.Size), rebuilds: untagged,
                              action: .command("docker", ["image", "rm", untagged || image.Tag == "<none>" ? image.ID : "\(image.Repository):\(image.Tag)"]), kind: "Images"))
        }
        for container in usage.Containers ?? [] where ["exited", "created", "dead"].contains(container.State) {
            items.append(Item(group: .docker, name: container.Names,
                              detail: "Stopped container. Files saved inside it are lost",
                              size: bytes(container.Size), rebuilds: false, action: .command("docker", ["container", "rm", container.ID]), kind: "Containers"))
        }
        for volume in usage.Volumes ?? [] where volume.Links == "0" {
            let project = volume.Labels?.split(separator: ",").first { $0.hasPrefix("com.docker.compose.project=") }?.split(separator: "=").last
            items.append(Item(group: .docker, name: volume.Name,
                              detail: "Volume\(project.map { " from \($0)" } ?? ""). Often a database, and it can’t be recovered",
                              size: bytes(volume.Size), rebuilds: false, action: .command("docker", ["volume", "rm", volume.Name]), kind: "Volumes"))
        }
        return items.sorted { $0.size > $1.size }
    }

    static func shortID(_ id: String) -> String { String(id.replacingOccurrences(of: "sha256:", with: "").prefix(12)) }

    /// Docker prints sizes such as "13.17GB" and "66.16MB (virtual 1.2GB)".
    static func bytes(_ text: String) -> Int64 {
        let first = text.split(separator: " ").first.map(String.init) ?? ""
        let number = first.prefix { $0.isNumber || $0 == "." }
        let units: [String: Double] = ["B": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
        guard let value = Double(number), let unit = units[first.dropFirst(number.count).uppercased()] else { return 0 }
        return Int64(value * unit)
    }
}
