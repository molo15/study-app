#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""构建后打包：把 build/web 全部内容（含 .gz 预压缩）打成可直接部署的 zip。

zip 内为平铺结构（无顶层目录），解压后整体上传到 GitHub Pages 分支根目录、
对象存储桶或 nginx web 根目录即可。

用法：
    python tools/package_deploy.py [输出zip路径]
默认输出 build/web-deploy-study-app.zip
"""
import os
import sys
import zipfile

APP_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD_WEB = os.path.join(APP_ROOT, 'build', 'web')
DEFAULT_OUT = os.path.join(APP_ROOT, 'build', 'web-deploy-study-app.zip')


def main():
    out = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_OUT
    if not os.path.isdir(BUILD_WEB):
        print('ERROR: %s 不存在，请先运行 flutter build web' % BUILD_WEB)
        return 1

    if os.path.exists(out):
        os.remove(out)

    count = 0
    total = 0
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for root, _, files in os.walk(BUILD_WEB):
            for name in sorted(files):
                p = os.path.join(root, name)
                arc = os.path.relpath(p, BUILD_WEB).replace(os.sep, '/')
                zf.write(p, arc)
                count += 1
                total += os.path.getsize(p)

    zip_mb = os.path.getsize(out) / (1024 * 1024)
    print('OK: %s' % out)
    print('    %d 个文件，原始合计 %.2f MB，zip 体积 %.2f MB'
          % (count, total / (1024 * 1024), zip_mb))
    return 0


if __name__ == '__main__':
    sys.exit(main())
