# -*- coding: utf-8 -*-
"""
COS 对象响应头批量修复 / 巡检脚本
用途：把桶内所有对象的 Content-Disposition 从 attachment（强制下载）
      改为 inline（浏览器内直接打开），同时按扩展名校正 Content-Type。
      采用「对象 copy 到自身 + MetadataDirective=Replaced」原地替换元数据，
      不重新上传文件内容、不改变对象 key。

密钥从环境变量读取（不要把密钥写进代码/提交 git）：
  $env:COS_SECRET_ID  = "AKID...."
  $env:COS_SECRET_KEY = "...."
用法：
  python tools/cos_fix_headers.py            # 执行修复
  python tools/cos_fix_headers.py --check    # 只巡检不修改
"""
import os
import sys
import mimetypes

# ---- 固定配置（本项目）----
REGION = "ap-beijing"
BUCKET = "study-app-web-1409305754"

# 扩展名 -> 正确 MIME（mimetypes 在 Windows 上对部分类型识别不准，这里兜底）
MIME_OVERRIDE = {
    ".html": "text/html; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".mjs": "text/javascript; charset=utf-8",
    ".wasm": "application/wasm",
    ".json": "application/json; charset=utf-8",
    ".woff2": "font/woff2",
    ".woff": "font/woff",
    ".ttf": "font/ttf",
    ".otf": "font/otf",
    ".zip": "application/zip",
    ".png": "image/png",
    ".jpg": "image/jpeg",
    ".jpeg": "image/jpeg",
    ".svg": "image/svg+xml",
    ".ico": "image/x-icon",
    ".webmanifest": "application/manifest+json",
    ".map": "application/json; charset=utf-8",
    ".txt": "text/plain; charset=utf-8",
}


def guess_mime(key: str, current: str) -> str:
    """优先保留现有 Content-Type（去掉可能的参数），扩展名兜底。"""
    ext = os.path.splitext(key)[1].lower()
    if ext in MIME_OVERRIDE:
        return MIME_OVERRIDE[ext]
    if current:
        return current
    mt, _ = mimetypes.guess_type(key)
    return mt or "application/octet-stream"


def main():
    check_only = "--check" in sys.argv
    sid = os.environ.get("COS_SECRET_ID", "").strip()
    skey = os.environ.get("COS_SECRET_KEY", "").strip()
    if not sid or not skey:
        print("ERROR: 未读到环境变量 COS_SECRET_ID / COS_SECRET_KEY")
        sys.exit(2)

    from qcloud_cos import CosConfig, CosS3Client
    from qcloud_cos.cos_exception import CosServiceError

    client = CosS3Client(CosConfig(Region=REGION, SecretId=sid, SecretKey=skey, Scheme="https"))

    # 1) 递归列出全部对象
    keys = []
    token = ""
    while True:
        resp = client.list_objects(Bucket=BUCKET, Marker=token, MaxKeys=1000)
        for item in resp.get("Contents", []):
            k = item["Key"]
            if not k.endswith("/"):  # 跳过"目录"占位
                keys.append(k)
        if resp.get("IsTruncated") == "true":
            token = resp.get("NextMarker", "")
        else:
            break
    print(f"桶 {BUCKET} 共 {len(keys)} 个对象；模式={'只巡检' if check_only else '修复'}")

    fixed, skipped, bad = 0, 0, []
    for i, key in enumerate(keys, 1):
        try:
            head = client.head_object(Bucket=BUCKET, Key=key)
            cur_disp = head.get("Content-Disposition", "")
            cur_type = head.get("Content-Type", "")
            new_type = guess_mime(key, cur_type)
            need = (cur_disp.strip().lower().startswith("attachment")) or (new_type != cur_type and not cur_type)

            if check_only:
                flag = "需修复" if cur_disp.lower().startswith("attachment") else "正常"
                print(f"[{i}/{len(keys)}] {flag:4s} {key}  disp='{cur_disp}' type='{cur_type}'")
                if cur_disp.lower().startswith("attachment"):
                    fixed += 1
                continue

            if not need:
                skipped += 1
                continue

            # 2) copy 到自身，Replaced 重写元数据：Content-Disposition=inline + 正确 Content-Type
            client.copy_object(
                Bucket=BUCKET,
                Key=key,
                CopySource={"Bucket": BUCKET, "Region": REGION, "Key": key},
                MetadataDirective="Replaced",
                ContentDisposition="inline",
                ContentType=new_type,
            )
            fixed += 1
            print(f"[{i}/{len(keys)}] FIXED {key}  ({cur_disp or '-'} -> inline; {new_type})")
        except CosServiceError as e:
            bad.append((key, str(e)))
            print(f"[{i}/{len(keys)}] ERROR {key}: {e.get_status_code()} {e.get_error_msg()}")

    print("-" * 60)
    if check_only:
        print(f"巡检完成：{fixed} 个对象带 attachment（需修复），其余正常。")
    else:
        print(f"修复完成：改写 {fixed}，本就正常跳过 {skipped}，失败 {len(bad)}。")
        if bad:
            for k, e in bad:
                print("  FAIL:", k, e)
            sys.exit(1)


if __name__ == "__main__":
    main()
