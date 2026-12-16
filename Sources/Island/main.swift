import Foundation
import IslandKit

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.isEmpty {
    IslandApplication.run()
} else {
    exit(Client.run(arguments))
}
