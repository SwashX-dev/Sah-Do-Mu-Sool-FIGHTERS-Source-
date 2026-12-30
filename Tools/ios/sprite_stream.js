// Inline in Godot's drawElementsInstanced glue, where the active VAO's
// offset is known. Use the same array buffer, unmodified, as a std140
// block. This avoids the instanced attribute path on mobile WebKit
// without reading back GPU memory or repacking data per frame.
if (GLctx.currentProgram?.sdmsStream) {
    const gl = GLctx;
    const program = gl.currentProgram;
    if (program.sdmsSlot === undefined) {
        program.sdmsSlot = gl.getParameter(gl.MAX_UNIFORM_BUFFER_BINDINGS) - 1;
        gl.uniformBlockBinding(program, gl.getUniformBlockIndex(program, 'CanvasStream'), program.sdmsSlot);
    }
    const vao = gl.sdmsVao || gl;
    const slot = program.sdmsSlot;
    let record = vao.sdmsOffset / 128;
    let remaining = primcount;
    while (remaining > 0) {
        // The engine allocates in whole 16 KiB windows. A text run can
        // start between two windows and span several more.
        const first = record % 128;
        const length = Math.min(128 - first, remaining);
        gl.bindBufferRange(gl.UNIFORM_BUFFER, slot, vao.sdmsBuffer, (record - first) * 128, 16384);
        gl.drawArrays(gl.TRIANGLES, first * 6, length * 6);
        remaining -= length;
        record += length;
    }
    gl.bindBufferBase(gl.UNIFORM_BUFFER, slot, null);
    gl.bindBuffer(gl.UNIFORM_BUFFER, gl.sdmsUniform || null);
    return;
}
