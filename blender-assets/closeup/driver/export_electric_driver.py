"""Export the ED-02 product collection from electric_ph2_driver.blend to glTF.

Run with the Blender headless tool, electric_ph2_driver.blend as the input,
and preload material,uv_tools. Run bake_electric_driver.gd in Godot next.
Never save the open Blender working copy after generating the runtime UVs.
"""

import json
from array import array
from pathlib import Path

import bpy


def bake_micro_normals(asset):
    # These materials only vary their normals procedurally. Keep the original BSDF
    # factors and preserve the object-space grain as tangent-space normal maps.
    for obj in asset.all_objects:
        if obj.type != 'MESH' or not obj.material_slots:
            continue
        original = obj.material_slots[0].material
        if original is None or original.node_tree is None:
            continue
        tree = original.node_tree
        if not any(node.type == 'BUMP' for node in tree.nodes):
            continue
        obj.data = obj.data.copy()
        material = original.copy()
        material.name = f'{original.name} ({obj.name})'
        obj.material_slots[0].material = material
        uv = K.dsh_uv_api['smart_project'](objects=[obj.name], island_margin=0.02)
        if not json.loads(uv)['ok']:
            raise RuntimeError(f'ED-02 UV projection failed for {obj.name}: {uv}')
        resolution = 1024 if obj.dimensions.length > 0.06 else 256
        baked = K.dsh_material_api['bake'](
            objects=[obj.name], bake_type='NORMAL', resolution=resolution,
            samples=1, margin=4, save=False,
        )
        if not json.loads(baked)['ok']:
            raise RuntimeError(f'ED-02 normal bake failed for {obj.name}: {baked}')
        tree = material.node_tree
        texture = next(node for node in tree.nodes if node.type == 'TEX_IMAGE')
        image = texture.image
        # Changing the colorspace reloads the generated image. Restore the
        # baked channel values so exported tangent normals stay linear.
        pixels = array('f', [0.0]) * len(image.pixels)
        image.pixels.foreach_get(pixels)
        image.colorspace_settings.name = 'Non-Color'
        image.pixels.foreach_set(pixels)
        image.update()
        normal = tree.nodes.new('ShaderNodeNormalMap')
        tree.links.new(texture.outputs['Color'], normal.inputs['Color'])
        tree.links.new(normal.outputs['Normal'], tree.nodes.get('Principled BSDF').inputs['Normal'])


def export_driver():
    scene = bpy.data.scenes['ED-02 · model']
    asset = bpy.data.collections['ElectricDriver']
    bpy.context.window.scene = scene
    layer = bpy.context.view_layer
    scene.frame_set(1)

    # Stable names for the runtime controls and individual emitters.
    names = {'Directional lightpipe': 'Directional_Lightpipe'}
    names.update({f'Worklight lens {i}': f'Worklight_Lens_{i}' for i in range(1, 4)})
    renamed = [(asset.all_objects[original], original) for original in names]
    previously_selected = [obj for obj in layer.objects if obj.select_get(view_layer=layer)]
    output = Path(bpy.data.filepath).with_suffix('.glb')

    try:
        for obj, original in renamed:
            obj.name = names[original]
        with bpy.context.temp_override(scene=scene, view_layer=layer):
            bake_micro_normals(asset)
            for obj in layer.objects:
                obj.select_set(obj.name in asset.all_objects, view_layer=layer)
            result = bpy.ops.export_scene.gltf(
                filepath=str(output),
                use_selection=True,
                use_active_scene=True,
                export_format='GLB',
                export_yup=True,
                export_apply=True,
                export_animations=False,
            )
        if result != {'FINISHED'}:
            raise RuntimeError(f'ED-02 export failed: {result}')
    finally:
        for obj, original in renamed:
            obj.name = original
        for obj in layer.objects:
            obj.select_set(obj in previously_selected, view_layer=layer)

    print(f'Exported {len(asset.all_objects)} ED-02 nodes to {output}')


if __name__ == '__main__':
    export_driver()
