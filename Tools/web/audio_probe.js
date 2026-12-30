// Test-only Web Audio output probe. Leave the engine's destination connected.
(() => {
    window.mix = {peak: 0, outputs: []};
    const connect = AudioNode.prototype.connect;
    AudioNode.prototype.connect = function (node, ...args) {
        if (node === this.context.destination) {
            const meter = this.context.createAnalyser();
            connect.call(this, meter);
            mix.outputs.push(meter);
        }
        return connect.call(this, node, ...args);
    };
    const data = new Float32Array(2048);
    setInterval(() => {
        for (const meter of mix.outputs) {
            meter.getFloatTimeDomainData(data);
            for (const x of data) mix.peak = Math.max(mix.peak, Math.abs(x));
        }
    }, 25);
})();
