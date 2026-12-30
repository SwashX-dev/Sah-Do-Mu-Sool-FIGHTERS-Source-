// Canvas 2D backend for the single-threaded Godot 4.7.2 2D Web export.
// Read CanvasItem batches before presentation. The same SceneTree handles
// layout, clips, animation, input, network simulation, user data and audio.
// This path has no spatial, depth, particle feedback or custom GLSL passes.
(() => {
'use strict';
const surface = document.getElementById('canvas');
const original = surface.getContext.bind(surface);
let renderer;
surface.getContext = (kind, ...args) => {
    if (globalThis.fightersCanvas2D && kind === 'webgl2') {
        if (!renderer) renderer = makeRenderer(surface, original('2d', {alpha:false}));
        return renderer;
    }
    return original(kind, ...args);
};

const gl = WebGL2RenderingContext;
const colors = (r,g,b) => 'rgb('+Math.round(r*255)+','+Math.round(g*255)+','+Math.round(b*255)+')';
function plane(w,h) {
    const p = document.createElement('canvas');
    p.width=w; p.height=h;
    return p;
}
function half(n) {
    const e=(n>>10)&31;
    return (n&32768?-1:1)*(e?1+(n&1023)/1024:(n&1023)/2048)*2**(e-15);
}
// Canvas equivalents for the two animated UI materials. Use the same fill,
// cover and reveal values as the engine so focus and transitions stay in sync.
function stroke(c,x,y,width,height,ragged,seed) {
    if (width<=0) return;
    const rows=Math.min(62,Math.ceil(height/2)), dy=height/rows;
    c.beginPath();
    for(let i=0;i<rows;i++) {
        const noise=Math.sin((i+seed)*91.217)*2371.57;
        c.rect(x,y+i*dy,Math.max(0,width-ragged*(noise-Math.floor(noise))),dy+0.25);
    }
    c.fill();
}
function upload(t,w,h,format,bytes,offset) {
    if (!t || !bytes || !w || !h) return;
    const data = new Uint8Array(bytes.buffer, bytes.byteOffset + offset * bytes.BYTES_PER_ELEMENT);
    const p = t.image || plane(w,h);
    if (p.width!==w || p.height!==h) { p.width=w; p.height=h; }
    const c=p.getContext('2d');
    const img=c.createImageData(w,h);
    const d=img.data;
    t.font = format===gl.LUMINANCE_ALPHA;
    if (format===gl.RGBA) d.set(data.subarray(0,d.length));
    else {
        for(let i=0,j=0;i<d.length;i+=4) {
            const v=data[j++];
            d[i]=v;
            d[i+1]=format===gl.RGB?data[j++]:v;
            d[i+2]=format===gl.RGB?data[j++]:v;
            d[i+3]=t.font?data[j++]:255;
        }
    }
    c.putImageData(img,0,0);
    t.image=p;
    t.tones=new Map();
}
function tinted(t, color) {
    if (!t.font || color==='rgb(255,255,255)') return t.image;
    if(t.tones.has(color)) return t.tones.get(color);
    const p=plane(t.image.width,t.image.height);
    const c=p.getContext('2d');
    c.drawImage(t.image,0,0);
    c.globalCompositeOperation='source-in';
    c.fillStyle=color;
    c.fillRect(0,0,p.width,p.height);
    if(t.tones.size>=4) t.tones.delete(t.tones.keys().next().value);
    t.tones.set(color,p);
    return p;
}
function makeRenderer(canvas,c) {
    const bindings={}, textures=[], base={attrs:[]};
    let vao=base, unit=0, frame=null, clearColor='#000', scissor=false, material;
    let clip=[0,0,0,0], view=[0,0,0,0], canvasData, program, solid=[1,1,1,1];
    const buffer = target=>target===gl.ELEMENT_ARRAY_BUFFER?vao.index:bindings[target];
    function storage(b, length) {
        b.bytes=new Uint8Array(length);
        b.values=new Float32Array(b.bytes.buffer,0,length>>2);
    }
    function copy(b,start,src,offset=0,size=0) {
        const span = (size || src.length-offset)*src.BYTES_PER_ELEMENT;
        const bytes = new Uint8Array(src.buffer,src.byteOffset+offset*src.BYTES_PER_ELEMENT,span);
        b.bytes.set(bytes,start);
    }
    function attrib(i,n,type,normalized,stride,offset) {
        vao.attrs[i]={buf:bindings[gl.ARRAY_BUFFER],stride:stride/4,offset:offset/4};
    }
    function draw(mode,count,type,offset,instances) {
        const a=vao.attrs[8];
        if (!a || !a.buf || !canvasData || !frame || view[2]!==canvas.width) return;
        const f=a.buf.values, u=canvasData.values, tex=textures[0];
        if (!u || !f || !u[0]) return;
        c.save();
        if (scissor) {
            c.beginPath();
            // The offscreen target is Y-flipped at presentation by Godot.
            // Canvas uses the same top-left origin as the scene's scissor.
            c.rect(...clip);
            c.clip();
        }
        const mesh=vao.attrs[0], primitive=program?.primitive;
        const idx = type && vao.index ? (type===gl.UNSIGNED_INT?new Uint32Array(vao.index.bytes.buffer,offset,count):new Uint16Array(vao.index.bytes.buffer,offset,count)):null;
        for(let n=0;n<instances;n++) {
            const i=a.offset+a.stride*n;
            c.setTransform(u[0],u[1],u[4],u[5],u[12],u[13]);
            c.transform(f[i],f[i+1],f[i+2],f[i+3],f[i+4],f[i+5]);
            if(primitive) {
                const h=new Uint16Array(f.buffer,(i+20)*4,4);
                c.fillStyle=colors(half(h[0]),half(h[1]),half(h[2]));
                c.globalAlpha=half(h[3])*u[51];
                c.beginPath();
                c.moveTo(f[i+8],f[i+9]); c.lineTo(f[i+10],f[i+11]); c.lineTo(f[i+12],f[i+13]);
                c.fill();
                continue;
            }
            const alpha=Math.min(1, f[i+11]*u[51]);
            if (!(alpha>0)) continue;
            const color=colors(f[i+8]*u[48],f[i+9]*u[49],f[i+10]*u[50]);
            c.globalAlpha=alpha;
            if (mesh?.buf?.values && program?.mesh) {
                const v=mesh.buf.values, col=vao.attrs[3], uv=vao.attrs[4];
                if (uv?.buf?.values && tex?.image?.width>4) {
                    const img=tex.image, coords=uv.buf.values;
                    // Dense running poses use a deformed rectangular atlas
                    // grid. Keep the painted pose and animated frame without
                    // hundreds of subpixel seams between clipped triangles.
                    let x=Infinity,y=Infinity,r=-Infinity,b=-Infinity;
                    let s=Infinity,t=Infinity,s1=-Infinity,t1=-Infinity;
                    for(let j=0;j<count;j++) {
                        const k=idx?idx[j]:offset+j;
                        const pos=mesh.offset+k*mesh.stride, q=uv.offset+k*uv.stride;
                        x=Math.min(x,v[pos]); r=Math.max(r,v[pos]);
                        y=Math.min(y,v[pos+1]); b=Math.max(b,v[pos+1]);
                        s=Math.min(s,coords[q]); s1=Math.max(s1,coords[q]);
                        t=Math.min(t,coords[q+1]); t1=Math.max(t1,coords[q+1]);
                    }
                    if(s1>s && t1>t) c.drawImage(img,s*img.width,t*img.height,(s1-s)*img.width,(t1-t)*img.height,x,y,r-x,b-y);
                    continue;
                }
                c.fillStyle=colors(solid[0]*f[i+8],solid[1]*f[i+9],solid[2]*f[i+10]);
                c.globalAlpha=Math.min(1,alpha*solid[3]);
                // Fill one path for solid-color polygons, so shared edges
                // don't show through semi-transparent controls.
                if (!col) c.beginPath();
                for(let j=0;j+2<count;j+=mode===gl.TRIANGLES?3:1) {
                    const k=idx?idx[j]:offset+j;
                    if (col?.buf?.values) {
                        const l=col.offset+k*col.stride, cv=col.buf.values;
                        c.fillStyle=colors(cv[l]*f[i+8],cv[l+1]*f[i+9],cv[l+2]*f[i+10]);
                        c.globalAlpha=Math.min(1,alpha*cv[l+3]);
                    }
                    if(col)c.beginPath();
                    for(let p=0;p<3;p++) {
                        const b=mesh.offset+(idx?idx[j+p]:offset+j+p)*mesh.stride;
                        if(p===0)c.moveTo(v[b],v[b+1]);
                        else c.lineTo(v[b],v[b+1]);
                    }
                    c.closePath();
                    if(col)c.fill();
                }
                if(!col)c.fill();
                continue;
            }
            const x=f[i+16],y=f[i+17],w=Math.abs(f[i+18]),h=Math.abs(f[i+19]);
            if(!(w*h>0)) continue;
            const params=material?.values;
            if (program?.brush && params) {
                c.fillStyle=color;
                stroke(c,x,y,w*params[0],h,params[4],params[6]);
                continue;
            }
            if (program?.wipe && params) {
                const left=w*params[1], width=w*params[0]-left;
                c.fillStyle='#b3121b';
                stroke(c,x+left,y,width*1.12,h,w*0.08,0.39);
                c.fillStyle='#090709';
                stroke(c,x+left,y,width*1.08,h,w*0.08,0.51);
                continue;
            }
            // The engine's default white swatch has a 4x4 base level.
            if(!tex?.image || tex.image.width<=4 && tex.image.height<=4) {
                c.fillStyle=color; c.fillRect(x,y,w,h);
                continue;
            }
            const img=tinted(tex,color);
            const sw=f[i+22], sh=f[i+23];
            c.translate(x+(sw<0?w:0),y+(sh<0?h:0));
            if(sw<0||sh<0)c.scale(sw<0?-1:1,sh<0?-1:1);
            if(sw && sh) c.drawImage(img,f[i+20]*img.width,f[i+21]*img.height,Math.abs(sw)*img.width,Math.abs(sh)*img.height,0,0,w,h);
        }
        c.restore();
    }
    const limits={
        [gl.MAX_TEXTURE_SIZE]:8192,[gl.VENDOR]:'Canvas 2D',[gl.RENDERER]:'FIGHTERS Canvas 2D',
        [gl.VERSION]:'WebGL 2.0',[gl.MAX_VERTEX_ATTRIBS]:16,[gl.MAX_TEXTURE_IMAGE_UNITS]:16,
        [gl.MAX_UNIFORM_BLOCK_SIZE]:65536,[gl.MAX_VERTEX_TEXTURE_IMAGE_UNITS]:16,
        [gl.MAX_SAMPLES]:1,[gl.MAX_VERTEX_UNIFORM_COMPONENTS]:4096,[gl.MAX_FRAGMENT_UNIFORM_COMPONENTS]:4096,
        [0x9122]:120,[0x9125]:120
    };
    const backend={
        canvas, get drawingBufferWidth(){return canvas.width},get drawingBufferHeight(){return canvas.height},
        getSupportedExtensions:()=>[],getExtension:()=>null,getParameter:k=>limits[k]??0,
        getContextAttributes:()=>({alpha:false,depth:false,antialias:false}),isContextLost:()=>false,
        getError:()=>0,checkFramebufferStatus:()=>gl.FRAMEBUFFER_COMPLETE,
        getShaderInfoLog:()=>'',getProgramInfoLog:()=>'',getShaderParameter:(_,k)=>k===gl.COMPILE_STATUS,
        getProgramParameter:(_,k)=>k===gl.LINK_STATUS||k===gl.VALIDATE_STATUS?1:0,
        getUniformBlockIndex:()=>gl.INVALID_INDEX,getUniformLocation:()=>null,
        getShaderSource:s=>s.source, shaderSource(s,source){s.source=source},
        attachShader(p,s){
            p.brush ||= s.source.includes('float m_ragged;');
            p.wipe ||= s.source.includes('float m_reveal;') && s.source.includes('float m_cover;');
            p.mesh ||= s.source.includes('#define USE_ATTRIBUTES');
            p.primitive ||= s.source.includes('#define USE_PRIMITIVE');
        },
        useProgram(p){program=p},
        createVertexArray:()=>({attrs:[]}),bindVertexArray(v){vao=v||base},
        bindBuffer(k,b){if(k===gl.ELEMENT_ARRAY_BUFFER)vao.index=b;else bindings[k]=b},
        bindBufferBase(k,i,b){
            bindings[k]=b;
            if(k===gl.UNIFORM_BUFFER&&i===0)canvasData=b;
            if(k===gl.UNIFORM_BUFFER&&i===4)material=b;
        },
        bindBufferRange(k,i,b){this.bindBufferBase(k,i,b)},
        bufferData(k,data,usage,off=0,size=0){
            const b=buffer(k);
            if (!b) throw new Error('Missing canvas buffer '+k);
            if(typeof data==='number')storage(b,data);
            else {storage(b,(size||data.length-off)*data.BYTES_PER_ELEMENT);copy(b,0,data,off,size)}
        },
        bufferSubData(k,start,data,off,size){copy(buffer(k),start,data,off,size)},
        vertexAttribPointer:attrib,vertexAttribIPointer:(i,n,t,s,o)=>attrib(i,n,t,false,s,o),
        vertexAttrib4f(i,...rgba){if(i===3)solid=rgba},
        disableVertexAttribArray(i){delete vao.attrs[i]},
        activeTexture(k){unit=k-gl.TEXTURE0},bindTexture(k,t){if(k===gl.TEXTURE_2D)textures[unit]=t},
        texImage2D(k,l,fmt,w,h,b,format,type,data,offset=0){
            if(k===gl.TEXTURE_2D&&!l&&type===gl.UNSIGNED_BYTE)upload(textures[unit],w,h,format,data,offset);
        },
        deleteTexture(t){if(t?.image){t.image.width=0;t.image=null;t.tones.clear()}},
        bindFramebuffer(k,f){if(k!==gl.READ_FRAMEBUFFER)frame=f},
        viewport(...r){view=r},scissor(...r){clip=r},
        enable(k){if(k===gl.SCISSOR_TEST)scissor=true},disable(k){if(k===gl.SCISSOR_TEST)scissor=false},
        clearColor(r,g,b){clearColor=colors(r,g,b)},
        clear(mask){if((mask&gl.COLOR_BUFFER_BIT)&&view[2]===canvas.width&&frame){
            c.fillStyle=clearColor;c.fillRect(0,0,canvas.width,canvas.height);
        }},
        drawElementsInstanced:draw,drawArraysInstanced:(m,o,n,i)=>draw(m,n,0,o,i),
        fenceSync:()=>({}), getSyncParameter:()=>gl.SIGNALED
    };
    // Other GL calls configure stages which this backend does not execute.
    const create=()=>({}), ignore=()=>{};
    return new Proxy(backend,{get(obj,key){
        if(key in obj)return obj[key];
        if(typeof key!=='string')return undefined;
        if(key in gl)return gl[key];
        if(key.startsWith('create'))return create;
        if(typeof gl.prototype[key]==='function')return ignore;
    }});
}
})();
