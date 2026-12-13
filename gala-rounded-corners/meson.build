project('gala-rounded-corners', 'c', 'vala',
    version: '1.0.0',
    license: 'GPL-3.0-or-later',
    meson_version: '>= 0.60.0',
)

cc = meson.get_compiler('c')

gala_dep = dependency('gala', version: '>= 8.6.0')
libmutter_dep = dependency('libmutter-51', version: '>= 51')
mutter_dep = [
    libmutter_dep,
    dependency('mutter-mtk-51'),
    dependency('mutter-cogl-51'),
    dependency('mutter-clutter-51'),
]
mutter_typelib_dir = libmutter_dep.get_variable('typelibdir')

glib_dep = dependency('glib-2.0')
gobject_dep = dependency('gobject-2.0')
gio_dep = dependency('gio-2.0')
gio_unix_dep = dependency('gio-unix-2.0')
gee_dep = dependency('gee-0.8')
m_dep = cc.find_library('m', required: false)

vapi_dir = meson.current_source_dir() / 'vapi'

c_flags = [
    '-DCLUTTER_ENABLE_COMPOSITOR_API',
    '-DCLUTTER_ENABLE_EXPERIMENTAL_API',
    '-DCOGL_ENABLE_EXPERIMENTAL_API',
    '-DCOGL_ENABLE_EXPERIMENTAL_2_0_API',
]

vala_flags = [
    '--vapidir=' + vapi_dir,
    '--define=HAS_MUTTER51',
]

plugin_sources = files(
    'src/Config.vala',
    'src/ShaderEffect.vala',
    'src/WindowTracker.vala',
    'src/Main.vala',
)

gala_lib_dir = join_paths(get_option('prefix'), get_option('libdir'), 'gala')

shared_module('rounded-corners',
    plugin_sources,
    dependencies: [
        gala_dep,
        mutter_dep,
        glib_dep,
        gobject_dep,
        gio_dep,
        gio_unix_dep,
        gee_dep,
        m_dep,
    ],
    vala_args: vala_flags,
    c_args: c_flags,
    install_rpath: gala_lib_dir + ':' + mutter_typelib_dir,
    install: true,
    install_dir: join_paths(get_option('libdir'), 'gala', 'plugins'),
)
