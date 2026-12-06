"""Bake fitted service-glove panels onto the rest mesh. Coordinates are millimetres."""
import math

import bpy
import numpy as np


SIZE = 1024
# Display-referred sRGB bytes. The fourth channel is linear perceptual roughness.
KNIT = (59, 96, 104, 231)
GUSSET = (47, 69, 75, 226)
STITCH = (139, 159, 150, 221)
PALM = (48, 57, 59, 174)
BINDING = (42, 53, 56, 226)
AMBER = (206, 149, 78, 207)


def fade(value):
    t = np.clip(value, 0, 1)
    return t * t * (3 - 2 * t)


def paint(surface, ink, mask):
    surface += (np.array(ink, dtype='f') - surface) * mask[:, None]


def digit_paths(body, side):
    """Read the same control centres that will drive the skin, in right-hand rest space."""
    bpy.context.view_layer.update()
    to_mesh = body.matrix_world.inverted()
    mirror = np.array((-1 if side == 'L' else 1, 1, 1), dtype='f')
    paths = []
    for name, base_width in [('Index', 8.8), ('Middle', 9.0), ('Ring', 8.45),
                             ('Little', 7.4), ('Thumb', 9.5)]:
        tags = ('CMC', 'MCP', 'IP', 'tip') if name == 'Thumb' else ('MCP', 'PIP', 'DIP', 'tip')
        points = []
        for tag in tags:
            marker = bpy.data.objects[f'service_glove_{side.lower()}__{name}_{tag}']
            points.append(np.array(to_mesh @ marker.matrix_world.translation) * 1000 * mirror)
        paths.append((name, base_width, np.array(points, dtype='f')))
    return paths


def surface_atlas(body, mesh, coords, side):
    # Unfold independent surfaces before painting. A front/back projection collapses the
    # fourchettes and can assign inner web pixels to a neighbouring finger in a grip.
    for obj in bpy.context.selected_objects:
        obj.select_set(False)
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    layer = mesh.uv_layers.active or mesh.uv_layers.new(name='Sewn panels')
    layer.name = 'Sewn panels'
    layer.active_render = True
    bpy.ops.object.mode_set(mode='EDIT')
    try:
        bpy.ops.mesh.select_all(action='SELECT')
        bpy.ops.uv.smart_project(angle_limit=math.radians(72), island_margin=.007,
                                 margin_method='FRACTION', correct_aspect=False)
    finally:
        bpy.ops.object.mode_set(mode='OBJECT')
    # Edit mode recreates the RNA UV layer. Read the current handle and rasterize by loop.
    uv = np.empty((len(mesh.loops), 2), dtype='f')
    mesh.uv_layers.active.data.foreach_get('uv', uv.ravel())
    normals = np.empty_like(coords)
    mesh.vertices.foreach_get('normal', normals.ravel())
    mirror = np.array((-1 if side == 'L' else 1, 1, 1), dtype='f')
    samples = np.column_stack((coords * mirror, normals * mirror))
    atlas = np.empty((SIZE, SIZE, 6), dtype='f')
    covered = np.zeros((SIZE, SIZE), dtype=bool)
    mesh.calc_loop_triangles()
    for tri in mesh.loop_triangles:
        points = uv[list(tri.loops)] * SIZE
        (u0, v0), (u1, v1), (u2, v2) = points
        det = (v1-v2)*(u0-u2) + (u2-u1)*(v0-v2)
        if abs(det) < 1e-7:
            continue
        x0, y0 = np.maximum(0, np.floor(points.min(axis=0)).astype(int))
        x1, y1 = np.minimum(SIZE, np.ceil(points.max(axis=0)).astype(int))
        yy, xx = np.ogrid[y0:y1, x0:x1]
        px, py = xx + .5 - u2, yy + .5 - v2
        a = ((v1-v2)*px + (u2-u1)*py) / det
        b = ((v2-v0)*px + (u0-u2)*py) / det
        c = 1 - a - b
        hit = (a >= -1e-5) & (b >= -1e-5) & (c >= -1e-5)
        weights = np.column_stack((a[hit], b[hit], c[hit]))
        atlas[y0:y1, x0:x1][hit] = weights @ samples[list(tri.vertices)]
        covered[y0:y1, x0:x1][hit] = True
    return atlas[covered], covered


def shade(points, paths):
    x, y, z, nx, ny, nz = points.T
    face = nz / np.maximum(.01, np.sqrt(nx*nx + ny*ny + nz*nz))
    dorsal = fade((face + .08)/.62)
    surface = np.tile(np.array(KNIT, dtype='f'), (len(x), 1))
    # One dip-coated gripping surface. Its boundary rolls over each finger edge
    # and climbs the fingertip without creating separate guards or dark end caps.
    palm = 1 - fade((face + .37 + .075*np.sin(y/17 + .3*x/17))/.52)
    paint(surface, GUSSET, 1 - dorsal)
    best = np.full(len(x), np.inf, dtype='f')
    along = np.zeros_like(x)
    across = np.zeros_like(x)
    owner = np.zeros(len(x), dtype=int)
    for digit, (_, radius, path) in enumerate(paths):
        walked = 0.0
        for p, q in zip(path[:-1], path[1:]):
            axis = q-p
            length = np.linalg.norm(axis)
            dx, dy, dz = axis/length
            rx, ry, rz = x-p[0], y-p[1], z-p[2]
            u = rx*dx + ry*dy + rz*dz
            t = np.clip(u, 0, length)
            distance = ((rx-t*dx)**2 + (ry-t*dy)**2 + (rz-t*dz)**2)/radius**2
            nearest = distance < best
            owner[nearest] = digit
            along[nearest] = walked + u[nearest]
            across[nearest] = (rx[nearest]*dy - ry[nearest]*dx)/np.hypot(dx,dy)
            best = np.minimum(best, distance)
            walked += length

    creases = np.zeros_like(x)
    tread = np.zeros_like(x)
    for digit, (_, radius, path) in enumerate(paths):
        l0, l1, l2 = np.linalg.norm(np.diff(path,axis=0),axis=1)
        on_finger = (owner == digit)*fade((2.7-best)/.6)
        # The dip fades round the fingertip. Most of the nail bed stays woven.
        tip = fade((along - (l0+l1+.58*l2) - 4.5*face)/(.34*l2))
        palm = np.maximum(palm, on_finger*tip*(1-.18*dorsal))
        contact_width = np.exp(-(across/(.78*radius))**4)
        # Shallow molded chevrons stop at the flex joints. The smoother crests
        # catch a narrow highlight as the finger rolls onto a part.
        pad = fade((along-l0-l1+0.5)/3.0) * fade((l0+l1+l2+2.0-along)/2.6)
        groove = np.cos(math.tau*(along-.42*np.abs(across))/3.4)
        tread = np.maximum(tread, on_finger*contact_width*pad*fade((groove+.1)/.8))
        # Hairline flexion folds follow the direction of each joint, with no
        # transverse bands across the top of the phalanx.
        for joint in (l0, l0+l1):
            offset = along-joint + .14*across + .022*across**2
            fold = np.exp(-(offset/.68)**2) + .52*np.exp(-((offset+2.25)/.64)**2)
            creases += on_finger*contact_width*fold

    paint(surface, PALM, palm)
    paint(surface, (66, 74, 75, 145), palm*tread)
    # Thickness of the dip gradients gently over the central void and each
    # palm muscle. The forms still read when the game light is behind the hand.
    mound = np.exp(-((x + 13 + .34*(y-15))/15.2)**2 - ((y-36)/28)**2)
    mound += .84*np.exp(-((x-16-.16*(y-20))/14.8)**2 - ((y-41)/31)**2)
    well = np.exp(-((x-1)/13.5)**2 - ((y-49)/21)**2)
    surface[:,:3] += (palm*(6.8*mound-5.0*well))[:,None]
    # Three gently curved flexion creases lie inside the single palm coating.
    thumb_fold = x + 5.5 + .16*(y-35) + .0086*(y-34)**2
    crease_thumb = np.exp(-(thumb_fold/1.0)**2 - ((y-37)/27)**4)
    distal_fold = y-66 + .11*x + .0065*(x+4)**2
    crease_distal = np.exp(-(distal_fold/.92)**2 - ((x-2)/30)**4)
    central_fold = y-43 - .32*x + .006*(x-6)**2
    crease_middle = np.exp(-(central_fold/.84)**2 - ((x-6)/23)**4)
    creases += .88*crease_thumb + .78*crease_distal + .59*crease_middle
    surface[:,:3] -= (7.0*palm*np.minimum(1.25,creases))[:,None]

    # A fitted thumb dart tracks the side of the saddle. Its stitches taper out
    # below the index. No contrasting panel cuts through the knuckles.
    dart = x + 19 + .22*y + .0023*(y-25)**2
    dart_field = dorsal*fade((y+1)/11)*fade((62-y)/16)
    paint(surface, GUSSET, dart_field*(1-fade((dart+.5)/1.3))*.65)
    dash = .25 + .75*fade((np.cos(y*2.25+.4*x)+.15)*2)
    paint(surface, STITCH, dart_field*np.exp(-((dart-1.05)/.36)**2)*dash*.68)
    ulnar = 17.0+.16*y+2.6*np.sin(y/28) - x
    side_band = dorsal*fade((y+2)/10)*fade((86-y)/15)
    paint(surface, GUSSET, side_band*(1-fade((ulnar+1.5)/3.2))*.88)
    side_stitch = side_band*np.exp(-((ulnar-1.1)/.47)**2)
    paint(surface, STITCH, side_stitch*(.35+.65*fade(np.cos(y*2.3-.15*x)*2))*.78)
    # Banks of narrow stretch wales fan out along the extensors. Each fades
    # at both ends, leaving uninterrupted fabric over the knuckle itself.
    fan = .52+.48*np.clip(y/76,0,1)
    for ray, end in ((-23,70),(-6,77),(12,75),(26,64)):
        band = dorsal*fade((y-8)/19)*fade((end-y)/16)
        axis = (x - fan*ray - .8*np.sin(y/18))
        for shift in (-1.6,1.6):
            rib = axis-shift
            surface[:,:3] += (band*(4.1*np.exp(-(rib/.63)**2)-4.8*np.exp(-((rib-.92)/.74)**2)))[:,None]
    # Short relaxed folds on the dorsal hinge, nonuniform from one digit to the next.
    for digit, (_, radius, path) in enumerate(paths):
        l0, l1, _ = np.linalg.norm(np.diff(path,axis=0),axis=1)
        finger = dorsal*(owner == digit)*fade((2.0-best)/.5)*np.exp(-(across/(.72*radius))**4)
        for joint in (l0, l0+l1):
            fold = along-joint + .019*across**2 + .14*across
            knit_fold = 2.9*np.exp(-((fold-1.6)/.93)**2) - 6.1*np.exp(-((fold-.5)/.72)**2)
            knit_fold -= 3.4*np.exp(-((fold+2.35)/.75)**2)
            surface[:,:3] += (finger*knit_fold)[:,None]

    # A tubular knit cuff has a raked hem and narrow ribbing running around
    # the wrist. Only the compact woven loop carries the ochre identification.
    cuff_line = 2.0-.14*x+1.5*np.cos(x/16)
    cuff = fade((cuff_line-y)/2.3)
    paint(surface, BINDING, cuff*.88)
    cuff_depth = y+.14*x+2.2*face
    hem = cuff*np.exp(-((cuff_depth+27.5)/1.2)**2)
    paint(surface, STITCH, hem*.39)
    # A closed, slightly projecting undersleeve sits inside the folded welt.
    radial = np.sqrt(((x+1)/21.6)**2 + ((z-.7)/11.35)**2)
    sleeve = fade((-25.6-cuff_depth)/4.3)*fade((1.10-radial)/.13)
    sleeve = np.maximum(sleeve, fade((-32.3-cuff_depth)/2.1))
    paint(surface, (51, 65, 67, 238), sleeve)
    seam = np.exp(-((y-cuff_line+.9)/.50)**2)
    paint(surface, STITCH, seam*dorsal*(.35+.65*fade(np.cos(x*2.0)*2))*.58)
    label_x, label_y = x-13.5, y-cuff_line+10.0
    tag = dorsal*fade((1.0-(label_x/6.1)**4-(label_y/2.65)**4)/.28)
    paint(surface, (74, 85, 79, 229), tag)
    tack = np.maximum(np.exp(-((label_x+.4*label_y-2.6)/.59)**4),
                      np.exp(-((label_x+.4*label_y+.2)/.59)**4))
    paint(surface, AMBER, tag*tack*fade((2.0-abs(label_y))/.65))
    # Raised knit loops and the much finer stipple on matte palm foam survive
    # at close range, with enough falloff for lower-resolution mip levels.
    wale = x+.61*z+.65*np.sin(y/24)
    loop = np.abs((wale/1.18) % 1-.5)
    yarn = np.cos(math.tau*((y+.25*z)/1.16-1.05*loop))
    stipple = np.sin(3.1*x+2.1*z)*np.cos(3.6*y-1.2*z)
    rib = np.cos((x+.62*z)*3.45)
    grain = 3.25*yarn*(1-palm)*(1-cuff) + 2.1*stipple*palm*(1-cuff) + 3.5*rib*cuff
    surface[:,:3] += grain[:,None]
    return surface


def packed_image(name, rgb, color_space):
    image = bpy.data.images.new(name, SIZE, SIZE, alpha=False)
    image.colorspace_settings.name = color_space
    rgba = np.ones((SIZE, SIZE, 4), dtype='f')
    rgba[:, :, :3] = np.clip(rgb, 0, 255)/255
    image.pixels.foreach_set(rgba.ravel())
    image.pack()
    return image


def finish(mesh, coords, dye, side):
    body = bpy.context.view_layer.objects.active
    if body is None or body.data != mesh:
        body = next(obj for obj in bpy.context.scene.objects if obj.type == 'MESH' and obj.data == mesh)
    paths = digit_paths(body, side)
    samples, covered = surface_atlas(body, mesh, coords, side)
    atlas = np.empty((SIZE, SIZE, 4), dtype='f')
    atlas[:] = GUSSET
    atlas[covered] = np.concatenate([shade(samples[i:i+65536], paths) for i in range(0,len(samples),65536)])
    # A few texels of colour past each cut edge survive the lower mip levels.
    for _ in range(10):
        grown = covered.copy()
        for axis, step in ((0,1),(0,-1),(1,1),(1,-1)):
            new = ~grown & np.roll(covered,step,axis)
            atlas[new] = np.roll(atlas,step,axis)[new]
            grown |= new
        covered = grown

    material = bpy.data.materials.new('Field glove textile '+side)
    material.use_nodes = True
    nodes, links = material.node_tree.nodes, material.node_tree.links
    bsdf = nodes.get('Principled BSDF')
    color = nodes.new('ShaderNodeTexImage')
    color.image = packed_image('Field glove textile '+side, atlas[:,:,:3], 'sRGB')
    links.new(color.outputs['Color'], bsdf.inputs['Base Color'])
    # glTF stores roughness in green and metallic in blue. Use its native packing
    # so Godot receives both finishes in a single skinned surface and draw call.
    orm = np.zeros((SIZE, SIZE, 3), dtype='f')
    orm[:,:,0] = 255
    orm[:,:,1] = atlas[:,:,3]
    data = nodes.new('ShaderNodeTexImage')
    data.image = packed_image('Field glove finish '+side, orm, 'Non-Color')
    channels = nodes.new('ShaderNodeSeparateColor')
    links.new(data.outputs['Color'], channels.inputs['Color'])
    links.new(channels.outputs['Green'], bsdf.inputs['Roughness'])
    links.new(channels.outputs['Blue'], bsdf.inputs['Metallic'])
    nodes.active = color
    mesh.materials.clear()
    mesh.materials.append(material)
