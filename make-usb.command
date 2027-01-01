#!/bin/bash
cd "$(dirname "$0")" || exit 1
if [ "$(id -u)" != "0" ]; then
  echo "需要管理员权限来写 U 盘，请输入开机密码："
  sudo /usr/bin/env python3 make_usb.py
else
  /usr/bin/env python3 make_usb.py
fi
echo
read -r -p "按回车键退出..." _
