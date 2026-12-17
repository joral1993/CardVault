#!/usr/bin/env python3
"""
CardVault Daily Perks Feed Aggregator (Zero third-party dependencies).
Aggregates curated bank/Alipay/UnionPay/city-zone perks + public RSS deal feeds
into feeds/perks-feed.json for read-only consumption by the iOS CardVault app.
"""

from __future__ import annotations

import datetime as dt
import email.utils
import hashlib
import html
import json
import os
import re
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
OUTPUT_PATH = ROOT_DIR / "feeds" / "perks-feed.json"

RSSHUB_MIRRORS = [
    "https://rsshub.app",
    "https://rsshub.rssforever.com",
    "https://hub.slarker.me",
]

RSS_SOURCES = [
    ("飞客茶馆", "{mirror}/flyert/preferential/creditcard"),
    ("什么值得买·信用卡", "{mirror}/smzdm/keyword/%E4%BF%A1%E7%94%A8%E5%8D%A1"),
    ("什么值得买·立减", "{mirror}/smzdm/keyword/%E7%AB%8B%E5%87%8F"),
    ("什么值得买·云闪付", "{mirror}/smzdm/keyword/%E4%BA%91%E9%97%AA%E4%BB%98"),
    ("什么值得买·支付宝", "{mirror}/smzdm/keyword/%E6%94%AF%E4%BB%98%E5%AE%9D"),
    ("小红书·羊毛", "{mirror}/xiaohongshu/search/%E4%BF%A1%E7%94%A8%E5%8D%A1%E7%AB%8B%E5%87%8F"),
    ("什么值得买", "https://feed.smzdm.com/"),
]

BANK_KEYWORDS = {
    "农业银行": ["农业银行", "农行", "掌银", "精粹白", "浓情相伴"],
    "工商银行": ["工商银行", "工行", "爱购", "工银e生活", "融e借", "刷卡金"],
    "建设银行": ["建设银行", "建行", "龙支付", "建行生活", "大山白", "建融"],
    "招商银行": ["招商银行", "招行", "掌上生活", "经典白"],
    "中国银行": ["中国银行", "中行", "缤纷生活"],
    "交通银行": ["交通银行", "交行", "买单吧", "最红星期五"],
    "邮储银行": ["邮储银行", "邮储", "邮政储蓄"],
    "中信银行": ["中信银行", "中信", "动卡空间", "9分享兑"],
    "光大银行": ["光大银行", "光大", "阳光惠生活"],
    "浦发银行": ["浦发银行", "浦发", "浦大喜奔"],
    "民生银行": ["民生银行", "民生", "全民生活"],
    "兴业银行": ["兴业银行", "兴业", "兴业生活"],
    "平安银行": ["平安银行", "平安口袋", "口袋银行"],
    "广发银行": ["广发银行", "广发", "发现精彩"],
    "华夏银行": ["华夏银行", "华夏", "华彩生活"],
    "汇丰银行": ["汇丰银行", "汇丰"],
}

CHANNEL_KEYWORDS = {
    "alipay": ["支付宝", "花呗", "余额宝", "还款立减", "收款立减", "蚂蚁", "碰一下"],
    "unionpay": ["云闪付", "银联", "62vip", "62VIP", "无界卡", "闪付", "积点"],
    "city": [
        "城市专区", "本地专区", "地区专属", "区域", "地方", "本地优惠",
        "省市", "政企", "消费券", "分地区", "定向地区", "限地区",
    ],
    "bank": [
        "立减", "立减金", "刷卡金", "返现", "满减", "还款金",
        "信用卡", "储蓄卡", "银行卡", "消费达标", "积分", "年费",
    ],
}

CITIES = [
    "北京", "上海", "广州", "深圳", "苏州", "杭州", "南京", "长沙", "湖南",
    "昆明", "云南", "成都", "四川", "重庆", "武汉", "湖北", "西安", "陕西",
    "厦门", "福建", "青岛", "山东", "济南", "宁波", "浙江", "温州", "无锡",
    "常州", "南通", "徐州", "江苏", "合肥", "安徽", "福州", "泉州", "郑州",
    "河南", "天津", "大连", "沈阳", "辽宁", "哈尔滨", "黑龙江", "长春", "吉林",
    "太原", "山西", "石家庄", "河北", "南宁", "广西", "海口", "海南", "贵阳",
    "贵州", "兰州", "甘肃", "银川", "宁夏", "西宁", "青海", "呼和浩特",
    "内蒙古", "乌鲁木齐", "新疆", "佛山", "东莞", "珠海", "广东", "南昌", "江西",
]

FINANCE_REQUIRED_TERMS = [
    "支付宝", "云闪付", "银联", "立减", "还款", "刷卡金", "返现", "信用卡",
    "储蓄卡", "银行卡", "农行", "农业银行", "工行", "工商银行", "建行", "建设银行",
    "招行", "招商银行", "中行", "中国银行", "交行", "交通银行", "邮储", "中信",
    "光大", "浦发", "民生", "兴业", "平安", "广发", "华夏", "数币", "数字人民币",
    "微信立减金", "消费券",
]

CURATED_ITEMS = [
    {
        "id": "curated_alipay_repay_daily",
        "title": "支付宝 · 区域银行卡信用卡还款立减",
        "summary": "支付宝搜索「信用卡还款」或进入卡包领区域银行卡还款立减券（多地区农行/工行/建行/交行/中行储蓄卡还款满减 2~15 元），每日 0 点/10 点刷新名额。",
        "bankNames": ["农业银行", "工商银行", "建设银行", "交通银行", "中国银行"],
        "channels": ["alipay", "city", "bank"],
        "cities": [],
        "sourceName": "精选常驻",
        "linkURL": None,
        "scheduleType": "monthly",
        "weekday": 6,
        "dayOfMonth": 1,
        "hour": 9,
        "minute": 58,
    },
    {
        "id": "curated_alipay_pay_discount",
        "title": "支付宝 · 银行卡消费 / 碰一下 / 收款立减",
        "summary": "支付宝搜「银行卡优惠」查看各行消费立减与收款码/碰一下随机立减（含储蓄卡与信用卡叠加券），付款前先领券再支付。",
        "bankNames": [],
        "channels": ["alipay", "bank"],
        "cities": [],
        "sourceName": "精选常驻",
        "linkURL": None,
        "scheduleType": "weekly",
        "weekday": 6,
        "dayOfMonth": 1,
        "hour": 9,
        "minute": 55,
    },
    {
        "id": "curated_unionpay_local_coupon",
        "title": "云闪付 · 银行卡立减 & 城市区域消费券",
        "summary": "云闪付 App → 首页「本地精彩 / 政府消费券 / U惠」领取本市银行卡满减券与 62VIP 月度回血券，支持叠加多张银行卡。",
        "bankNames": [],
        "channels": ["unionpay", "city", "bank"],
        "cities": [],
        "sourceName": "精选常驻",
        "linkURL": None,
        "scheduleType": "weekly",
        "weekday": 6,
        "dayOfMonth": 1,
        "hour": 9,
        "minute": 58,
    },
    {
        "id": "curated_abc_city_zone",
        "title": "农业银行 · 城市本地专区（掌银热门活动）",
        "summary": "打开农行掌银 → 切换持卡城市 → 信用卡/本地优惠专区，查看各城市专属高端卡返现、本地商超加油立减、数币红包与区域达标礼。",
        "bankNames": ["农业银行"],
        "channels": ["bank", "city"],
        "cities": [],
        "sourceName": "精选常驻",
        "linkURL": None,
        "scheduleType": "monthly",
        "weekday": 6,
        "dayOfMonth": 1,
        "hour": 10,
        "minute": 0,
    },
    {
        "id": "curated_abc_alipay_unionpay",
        "title": "农业银行 · 天天返现 / 支付宝与云闪付立减",
        "summary": "农行掌银信用卡频道领「天天返现 / 浓情相伴」报名，搭配支付宝/云闪付支付满减，单笔达标返现直接入账。",
        "bankNames": ["农业银行"],
        "channels": ["alipay", "unionpay", "bank"],
        "cities": [],
        "sourceName": "精选常驻",
        "linkURL": None,
        "scheduleType": "monthly",
        "weekday": 6,
        "dayOfMonth": 1,
        "hour": 9,
        "minute": 58,
    },
    {
        "id": "curated_icbc_aigou_cashback",
        "title": "工商银行 · 爱购立减 & 刷卡金天天抽",
        "summary": "工银e生活 / 工行微信公号参与「爱购消费季」「刷卡金天天抽」，支付宝/微信/云闪付渠道消费自动抵扣刷卡金。",
        "bankNames": ["工商银行"],
        "channels": ["alipay", "unionpay", "bank"],
        "cities": [],
        "sourceName": "精选常驻",
        "linkURL": None,
        "scheduleType": "weekly",
        "weekday": 6,
        "dayOfMonth": 1,
        "hour": 10,
        "minute": 0,
    },
    {
        "id": "curated_ccb_city_life",
        "title": "建设银行 · 建行生活城市专区 & 支付宝/龙支付立减",
        "summary": "建行生活 App 领所在城市餐饮商超满减券，搭配支付宝/微信支付建行信用卡立减金与周六生活惠。",
        "bankNames": ["建设银行"],
        "channels": ["alipay", "bank", "city"],
        "cities": [],
        "sourceName": "精选常驻",
        "linkURL": None,
        "scheduleType": "weekly",
        "weekday": 7,
        "dayOfMonth": 1,
        "hour": 9,
        "minute": 58,
    },
    {
        "id": "curated_cmb_bocom_citic_alipay",
        "title": "招行 / 交行 / 中信 · 支付宝 & 云闪付周促立减",
        "summary": "每周三（招行）、每周五（交行最红星期五）、中信9分享兑及各行支付宝/云闪付满减券集中开抢。",
        "bankNames": ["招商银行", "交通银行", "中信银行"],
        "channels": ["alipay", "unionpay", "bank"],
        "cities": [],
        "sourceName": "精选常驻",
        "linkURL": None,
        "scheduleType": "weekly",
        "weekday": 6,
        "dayOfMonth": 1,
        "hour": 9,
        "minute": 58,
    },
]


def strip_html(raw: str) -> str:
    text = re.sub(r"<[^>]+>", " ", raw or "")
    text = html.unescape(text)
    text = re.sub(r"\s+", " ", text).strip()
    return text[:220]


def detect_banks(text: str) -> list[str]:
    found = []
    for bank, keywords in BANK_KEYWORDS.items():
        if any(k in text for k in keywords):
            found.append(bank)
    return found


def detect_cities(text: str) -> list[str]:
    return [c for c in CITIES if c in text]


def detect_channels(text: str, cities: list[str], banks: list[str]) -> list[str]:
    channels = []
    for ch, keywords in CHANNEL_KEYWORDS.items():
        if any(k in text for k in keywords):
            channels.append(ch)
    if cities and "city" not in channels:
        channels.append("city")
    if banks and "bank" not in channels:
        channels.append("bank")
    if not channels:
        channels.append("other")
    return channels


def is_relevant_perk(text: str) -> bool:
    return any(term in text for term in FINANCE_REQUIRED_TERMS)


def parse_pub_date(raw: str | None) -> str:
    now_iso = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    if not raw:
        return now_iso
    try:
        parsed = email.utils.parsedate_to_datetime(raw)
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=dt.timezone.utc)
        return parsed.astimezone(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    except Exception:
        return now_iso


def fetch_rss_items(source_name: str, url_template: str) -> list[dict]:
    urls = (
        [url_template.format(mirror=m) for m in RSSHUB_MIRRORS]
        if "{mirror}" in url_template
        else [url_template]
    )
    xml_bytes = None
    for url in urls:
        req = urllib.request.Request(
            url,
            headers={
                "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=15) as resp:
                if resp.status == 200:
                    xml_bytes = resp.read()
                    break
        except Exception as exc:
            print(f"[warn] skip {source_name} ({url}): {exc}")
            continue

    if not xml_bytes:
        return []

    items: list[dict] = []
    try:
        root = ET.fromstring(xml_bytes)
    except Exception as exc:
        print(f"[warn] invalid xml from {source_name}: {exc}")
        return []

    for node in root.findall(".//item")[:80]:
        title = strip_html(node.findtext("title") or "")
        desc = strip_html(node.findtext("description") or "")
        link = (node.findtext("link") or "").strip() or None
        pub = parse_pub_date(node.findtext("pubDate"))
        combined = f"{title} {desc}"
        if not title or not is_relevant_perk(combined):
            continue

        banks = detect_banks(combined)
        cities = detect_cities(combined)
        channels = detect_channels(combined, cities, banks)
        digest = hashlib.sha1((link or title).encode("utf-8")).hexdigest()[:12]
        items.append(
            {
                "id": f"rss_{digest}",
                "title": title,
                "summary": desc if desc else title,
                "bankNames": banks,
                "channels": channels,
                "cities": cities,
                "sourceName": source_name,
                "linkURL": link,
                "publishedAt": pub,
                "scheduleType": "once",
                "weekday": 6,
                "dayOfMonth": 1,
                "hour": 9,
                "minute": 58,
            }
        )
    return items


def load_previous_rss_items() -> list[dict]:
    if not OUTPUT_PATH.exists():
        return []
    try:
        data = json.loads(OUTPUT_PATH.read_text(encoding="utf-8"))
        return [i for i in data.get("items", []) if str(i.get("id", "")).startswith("rss_")]
    except Exception:
        return []


def main() -> None:
    now_iso = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    fetched_rss: list[dict] = []
    for name, url in RSS_SOURCES:
        fetched_rss.extend(fetch_rss_items(name, url))

    # Merge with previous live RSS items so transient outages keep recent deals (max 40 live items)
    merged_rss: dict[str, dict] = {}
    for item in fetched_rss + load_previous_rss_items():
        if item["id"] not in merged_rss:
            merged_rss[item["id"]] = item

    live_list = sorted(
        merged_rss.values(),
        key=lambda x: x.get("publishedAt", ""),
        reverse=True,
    )[:40]

    curated_with_ts = []
    for c in CURATED_ITEMS:
        entry = dict(c)
        entry["publishedAt"] = now_iso
        curated_with_ts.append(entry)

    payload = {
        "version": 1,
        "updatedAt": now_iso,
        "items": live_list + curated_with_ts,
    }

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_PATH.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"Wrote {len(payload['items'])} items ({len(live_list)} live + {len(curated_with_ts)} curated) to {OUTPUT_PATH}")


if __name__ == "__main__":
    main()
