import "../listenCommand"

ListenCommand {
    listenCmd: "~/.local/bin/stay-awake --listen"
    clickCmd: "~/.local/bin/stay-awake"
    icon: "󰛊"
    icons: [["^on$", "󰅶"]]
    alert: "^on$"
}
