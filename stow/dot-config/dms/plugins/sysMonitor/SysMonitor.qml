// One pill for CPU %, CPU temp, RAM % and every GPU's load + temp, all from
// DgopService. Click opens the built-in process list popout.
import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginComponent {
    id: root

    readonly property var gpus: DgopService.availableGpus ?? []
    property var heldGpuIds: []

    function pct(v) {
        return v == null ? "--%" : Math.round(v) + "%";
    }
    function deg(v) {
        return v == null ? "--°" : Math.round(v) + "°";
    }
    // 0 ok, 1 warn, 2 danger
    function sev(v, warn, danger) {
        return v > danger ? 2 : v > warn ? 1 : 0;
    }

    readonly property var segments: {
        const cpu = DgopService.cpuUsage, temp = DgopService.cpuTemperature, mem = DgopService.memoryUsage;
        const out = [
            { icon: "memory", text: pct(cpu), reserve: "88%", sev: sev(cpu, 60, 80) },
            { icon: "device_thermostat", text: deg(temp), reserve: "88°", sev: sev(temp, 65, 80) },
            { icon: "developer_board", text: pct(mem), reserve: "88%", sev: sev(mem, 60, 80) }
        ];
        for (const g of gpus) {
            const icon = g.driver === "nvidia" ? "videogame_asset" : "auto_awesome_mosaic";
            if (g.state === "suspended")
                out.push({ icon, dim: true, sev: 0 });
            else
                out.push({ icon, text: pct(g.usage) + " " + deg(g.temperature), reserve: "88% 88°", sev: Math.max(sev(g.usage, 60, 80), sev(g.temperature, 65, 80)) });
        }
        return out;
    }

    // dgop only reports stats for GPUs whose ids are registered.
    function syncGpuIds() {
        const want = gpus.map(g => g.pciId).filter(Boolean);
        for (const id of heldGpuIds)
            if (!want.includes(id))
                DgopService.removeGpuPciId(id);
        for (const id of want)
            if (!heldGpuIds.includes(id))
                DgopService.addGpuPciId(id);
        heldGpuIds = want;
    }
    onGpusChanged: syncGpuIds()
    Component.onCompleted: syncGpuIds()
    Component.onDestruction: {
        for (const id of heldGpuIds)
            DgopService.removeGpuPciId(id);
    }

    Ref {
        service: DgopService
        modules: ["cpu", "memory", "gpu"]
    }

    pillClickAction: (x, y, width, section, screen) => {
        DgopService.setSortBy("cpu");
        PopoutService.processListPopoutLoader.active = true;
        PopoutService.toggleProcessList(x, y, width, section, screen);
    }

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingS

            Repeater {
                model: root.segments

                Row {
                    required property var modelData
                    spacing: Theme.spacingXS
                    anchors.verticalCenter: parent.verticalCenter

                    DIcon {
                        name: modelData.icon
                        size: root.iconSize
                        opacity: modelData.dim ? 0.4 : 1
                        color: [Theme.widgetIconColor, Theme.tempWarning, Theme.tempDanger][modelData.sev]
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    NumericText {
                        visible: !modelData.dim
                        text: modelData.text ?? ""
                        reserveText: modelData.reserve ?? ""
                        font.pixelSize: root.textSize
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
    }
}
