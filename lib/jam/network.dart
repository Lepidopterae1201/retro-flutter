// Phalène Music, a music player.
// Copyright (C) 2026 Lepidopterae1201
// SPDX-License-Identifier: GPL-3.0-only
//
// This program is free software: you can redistribute it and/or modify it
// under the terms of the GNU General Public License version 3 as published by
// the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY; see
// the file LICENSE for the details.

import 'dart:io';

/// Tailscale gives its devices addresses in 100.64.0.0/10.
bool isTailscale(InternetAddress address) {
  final b = address.rawAddress;
  return b.length == 4 && b[0] == 100 && (b[1] & 0xC0) == 64;
}

bool _isPrivate(InternetAddress address) {
  final b = address.rawAddress;
  return b.length == 4 &&
      (b[0] == 10 ||
          (b[0] == 172 && (b[1] & 0xF0) == 16) ||
          (b[0] == 192 && b[1] == 168));
}

/// Guests must be on the local network, or on Tailscale if the host says so.
bool isAllowed(InternetAddress address, bool remote) =>
    _isPrivate(address) ||
    address.isLoopback ||
    address.isLinkLocal ||
    (remote && isTailscale(address));

typedef Candidate = (String, InternetAddress);

/// The address to show to guests: Wi-Fi or hotspot, never mobile data or a VPN.
InternetAddress? pickLocal(List<Candidate> candidates) {
  const never = ['rmnet', 'tun', 'ccmni', 'dummy', 'utun', 'pdp_ip'];
  const best = ['wlan', 'swlan', 'ap', 'en0', 'bridge'];
  InternetAddress? other;
  for (final (name, address) in candidates) {
    if (!_isPrivate(address) || never.any(name.startsWith)) continue;
    if (best.any(name.startsWith)) return address;
    other ??= address;
  }
  return other;
}

/// On the VPN only, as mobile networks use the same range.
InternetAddress? pickTailscale(List<Candidate> candidates) {
  for (final (name, address) in candidates) {
    if ((name.startsWith('tun') || name.startsWith('utun')) &&
        isTailscale(address)) {
      return address;
    }
  }
  return null;
}

Future<List<Candidate>> candidates() async => [
  for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
    for (final a in i.addresses) (i.name, a),
];
