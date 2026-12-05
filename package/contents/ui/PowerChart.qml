import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: chart
    property var points: []
    property double startTime: 0
    property double endTime: 0
    property color foreground: Kirigami.Theme.textColor
    property color solarColor: "#33bd78"
    property color loadColor: "#61a8fa"
    property color gridColor: "#e7a33e"
    property int leftMargin: 42
    property int rightMargin: 12
    property int topMargin: 13
    property int bottomMargin: 24
    readonly property real plotWidth: Math.max(1, width-leftMargin-rightMargin)
    readonly property real plotHeight: Math.max(1, height-topMargin-bottomMargin)
    readonly property var hovered: {
        if (!pointer.containsMouse || points.length === 0 ||
                pointer.mouseX < leftMargin || pointer.mouseX > width-rightMargin ||
                pointer.mouseY < topMargin || pointer.mouseY > height-bottomMargin) return null
        let t = startTime + (pointer.mouseX-leftMargin)/plotWidth*(endTime-startTime)
        let index = Math.max(0, Math.min(points.length-1, Math.round((t-points[0].time)/60000)))
        return points[index]
    }
    function x(t) { return leftMargin + (t-startTime)/Math.max(1,endTime-startTime)*plotWidth }
    function valid(v) { return typeof v === "number" && isFinite(v) }
    onPointsChanged: canvas.requestPaint()
    onStartTimeChanged: canvas.requestPaint()
    onEndTimeChanged: canvas.requestPaint()
    onForegroundChanged: canvas.requestPaint()
    onSolarColorChanged: canvas.requestPaint()
    onLoadColorChanged: canvas.requestPaint()
    onGridColorChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            let ctx = getContext("2d")
            ctx.clearRect(0,0,width,height)
            if (width<90 || height<45 || chart.endTime<=chart.startTime) return
            let keys=["solar","load","grid"]
            let colors=[chart.solarColor,chart.loadColor,chart.gridColor]
            let lo=0,hi=1000
            for(let p of chart.points) for(let k of keys) if(chart.valid(p[k])) {lo=Math.min(lo,p[k]);hi=Math.max(hi,p[k])}
            let step=Math.max(500,Math.ceil((hi-lo)/4/500)*500)
            lo=Math.floor(lo/step)*step
            hi=Math.ceil(hi/step)*step
            if(hi<=lo)hi=lo+step
            let y=function(v){return chart.topMargin+(hi-v)/(hi-lo)*chart.plotHeight}
            ctx.font="10px sans-serif"
            ctx.textBaseline="middle"
            ctx.textAlign="right"
            for(let v=lo;v<=hi;v+=step){
                ctx.globalAlpha=v===0?0.35:0.13
                ctx.strokeStyle=chart.foreground
                ctx.lineWidth=1
                ctx.beginPath();ctx.moveTo(chart.leftMargin,y(v));ctx.lineTo(width-chart.rightMargin,y(v));ctx.stroke()
                ctx.globalAlpha=0.8;ctx.fillStyle=chart.foreground
                ctx.fillText((v/1000).toFixed(step%1000?1:0),chart.leftMargin-5,y(v))
            }
            ctx.globalAlpha=0.8
            ctx.textAlign="left";ctx.fillText("kW",3,4)
            let ticks=width<300?2:4
            for(let i=0;i<=ticks;i++){
                let t=chart.startTime+(chart.endTime-chart.startTime)*i/ticks
                let px=chart.x(t)
                ctx.textAlign=i===0?"left":i===ticks?"right":"center"
                ctx.fillText(Qt.formatTime(new Date(t),"HH:mm"),px,height-9)
            }
            ctx.save()
            ctx.beginPath();ctx.rect(chart.leftMargin,chart.topMargin,chart.plotWidth,chart.plotHeight);ctx.clip()
            ctx.globalAlpha=1;ctx.lineWidth=1.7;ctx.lineJoin="round";ctx.lineCap="round"
            for(let j=0;j<keys.length;j++){
                let active=false,previous=0
                ctx.strokeStyle=colors[j];ctx.beginPath()
                for(let p of chart.points){
                    let v=p[keys[j]]
                    if(!chart.valid(v)){active=false;continue}
                    if(!active||p.time-previous>90000)ctx.moveTo(chart.x(p.time),y(v))
                    else ctx.lineTo(chart.x(p.time),y(v))
                    active=true;previous=p.time
                }
                ctx.stroke()
            }
            ctx.restore();ctx.globalAlpha=1
        }
    }
    Rectangle {
        visible: chart.hovered !== null
        x: chart.hovered ? chart.x(chart.hovered.time) : 0
        y: chart.topMargin
        height: chart.plotHeight
        width: 1
        color: chart.foreground
        opacity: 0.55
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }
}
