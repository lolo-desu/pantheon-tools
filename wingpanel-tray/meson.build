project(
    'wingpanel-indicator-tray',
    'vala', 'c',
    version: '1.0.0',
    license: 'MIT',
    meson_version: '>= 0.58.0'
)

wingpanel_dep = dependency('wingpanel-9')
wingpanel_indicatorsdir = wingpanel_dep.get_variable(pkgconfig: 'indicatorsdir')

shared_module(
    'tray',
    'src/Indicator.vala',
    'src/Watcher.vala',
    'src/ItemIndicator.vala',
    'src/DBusMenuView.vala',
    dependencies: [
        dependency('glib-2.0'),
        dependency('gobject-2.0'),
        dependency('gio-2.0'),
        dependency('gio-unix-2.0'),
        dependency('gmodule-2.0'),
        dependency('gee-0.8'),
        dependency('gtk4'),
        dependency('granite-7'),
        dependency('gdk-pixbuf-2.0'),
        wingpanel_dep,
    ],
    vala_args: ['--pkg=posix'],
    c_args: [
        '-Wno-unused-variable',
        '-Wno-unused-but-set-variable',
        '-Wno-discarded-qualifiers',
        '-Wno-incompatible-pointer-types',
        '-Wno-address',
    ],
    install: true,
    install_dir: wingpanel_indicatorsdir,
)
