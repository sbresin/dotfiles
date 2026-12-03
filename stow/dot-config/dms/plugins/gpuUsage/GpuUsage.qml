import "../listenCommand"

ListenCommand {
    listenCmd: "~/.local/bin/gpu-usage-listen"
    reserveText: text.includes(" / ") ? "100% / 100%" : "100%"
    icon: "󰢮"
    icons: [["intel.*", "󰍛"]]
    alert: "^.*(warn|hot)$"
}
