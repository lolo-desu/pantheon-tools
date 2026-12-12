project('gala-kimpanel', 'c', 'vala',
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
cairo_dep = dependency('cairo')
pango_dep = dependency('pango')
pangocairo_dep = dependency('pangocairo')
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
    'src/Theme.vala',
    'src/Renderer.vala',
    'src/DBusService.vala',
    'src/TrayBridge.vala',
    'src/PopupActor.vala',
    'src/Main.vala',
)

shared_module('kimpanel',
    plugin_sources,
    dependencies: [
        gala_dep,
        mutter_dep,
        glib_dep,
        gobject_dep,
        gio_dep,
        gio_unix_dep,
        gee_dep,
        cairo_dep,
        pango_dep,
        pangocairo_dep,
        m_dep,
    ],
    vala_args: vala_flags,
    c_args: c_flags,
    install_rpath: mutter_typelib_dir,
    install: true,
    install_dir: join_paths(get_option('libdir'), 'gala', 'plugins'),
)

# Standalone preview renderer (not installed) sharing Theme.vala + Renderer.vala verbatim
executable('gala-kimpanel-preview',
    files(
        'src/Theme.vala',
        'src/Renderer.vala',
        'src/PreviewMain.vala',
    ),
    dependencies: [
        glib_dep,
        gobject_dep,
        cairo_dep,
        pango_dep,
        pangocairo_dep,
        m_dep,
    ],
    install: false,
)
