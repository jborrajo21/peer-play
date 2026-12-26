struct StoredGame: Sendable {
  let moves: String
  let pgn: String
}

/// The expected files were written by python-chess, not by this app.
let storedGames = [
  StoredGame(
    moves: """
      e2e4 e7e5 g1f3 d7d6 d2d4 c8g4 d4e5 g4f3 d1f3 d6e5 f1c4 g8f6 f3b3 d8e7 b1c3 c7c6 c1g5 b7b5 \
      c3b5 c6b5 c4b5 b8d7 e1c1 a8d8 d1d7 d8d7 h1d1 e7e6 b5d7 f6d7 b3b8 d7b8 d1d8
      """,
    pgn: """
      [Event "PeerPlay"]
      [Site "?"]
      [Date "2026.12.26"]
      [Round "?"]
      [White "Ana"]
      [Black "Bo"]
      [Result "1-0"]

      1. e4 e5 2. Nf3 d6 3. d4 Bg4 4. dxe5 Bxf3 5. Qxf3 dxe5 6. Bc4 Nf6 7. Qb3 Qe7 8.
      Nc3 c6 9. Bg5 b5 10. Nxb5 cxb5 11. Bxb5+ Nbd7 12. O-O-O Rd8 13. Rxd7 Rxd7 14.
      Rd1 Qe6 15. Bxd7+ Nxd7 16. Qb8+ Nxb8 17. Rd8# 1-0

      """),
  StoredGame(
    moves: """
      d2d4 c7c5 d1d2 d8b6 d2d3 b6a5 d3c3 a5c3 b1c3 c5d4 e2e4 d4e3 f1b5 e3f2 e1f1 f2g1b b5d7 b8d7 \
      c3b1 d7f6 f1e2 c8g4 e2e1 e8c8 c2c4 d8d1
      """,
    pgn: """
      [Event "PeerPlay"]
      [Site "?"]
      [Date "2026.12.26"]
      [Round "?"]
      [White "Ana"]
      [Black "Bo"]
      [Result "0-1"]

      1. d4 c5 2. Qd2 Qb6 3. Qd3 Qa5+ 4. Qc3 Qxc3+ 5. Nxc3 cxd4 6. e4 dxe3 7. Bb5
      exf2+ 8. Kf1 fxg1=B 9. Bxd7+ Nxd7 10. Nb1 Ndf6 11. Ke2 Bg4+ 12. Ke1 O-O-O 13.
      c4 Rd1# 0-1

      """),
  StoredGame(
    moves: """
      b2b4 g7g5 c1b2 f8g7 h2h3 g7c3 b4b5 c3d2 d1d2 g5g4 d2d7 c8d7 b2f6 d8c8 f2f3 g4h3 e1d1 h7h6 \
      b1d2 e7f6 e2e4 h3g2 d1c1 g2h1b f1c4 e8d8 e4e5 h6h5 f3f4 d7e6 c4f1 d8d7 c1b1 e6a2 b1c1 h8h6 \
      f1h3 f6f5 d2e4 a2c4 e5e6 d7e6 e4g5 e6d7 a1a3 c4b5 a3d3 b5d3 h3f5 d7d8 g5e6 h6e6 c1d1 d3f1 \
      f5e4 f1h3 e4d5 d8e7 g1e2 h5h4 d5c6 e6e5 c2c3 e5d5 e2d4 h3g4 d1e1 d5e5 e1f1 e5e1 f1f2 e1e2 \
      f2g1 e2e1 g1f2 e1f1 f2f1 h1g2 f1g1 g2f1 d4f5 e7d8 f5d6 g4f5 d6f7 d8e7 f7d6 e7e6 c6d7 e6d7 \
      g1h2 c7d6 h2h1 d6d5 h1h2 f1e2 h2h1 e2f3 h1g1 c8c5 g1f1 f5h3 f1e1 c5f2 e1f2 d7d6 f2g1 d6e6 \
      f4f5 e6f5 g1h2 f5g5 h2g1 b7b5 g1f2 g8h6 f2g1 f3e2 g1h1 e2f3 h1h2 h6g4 h2g1 f3g2 c3c4 g5h6 \
      c4d5 g2e4 d5d6 b8d7
      """,
    pgn: """
      [Event "PeerPlay"]
      [Site "?"]
      [Date "2026.12.26"]
      [Round "?"]
      [White "Ana"]
      [Black "Bo"]
      [Result "1/2-1/2"]

      1. b4 g5 2. Bb2 Bg7 3. h3 Bc3 4. b5 Bxd2+ 5. Qxd2 g4 6. Qxd7+ Bxd7 7. Bf6 Qc8
      8. f3 gxh3 9. Kd1 h6 10. Nd2 exf6 11. e4 hxg2 12. Kc1 gxh1=B 13. Bc4 Kd8 14. e5
      h5 15. f4 Be6 16. Bf1 Kd7 17. Kb1 Bxa2+ 18. Kc1 Rh6 19. Bh3+ f5 20. Ne4 Bc4 21.
      e6+ Kxe6 22. Ng5+ Kd7 23. Ra3 Bxb5 24. Rd3+ Bxd3 25. Bxf5+ Kd8 26. Ne6+ Rxe6
      27. Kd1 Bf1 28. Be4 Bh3 29. Bd5 Ke7 30. Ne2 h4 31. Bc6 Re5 32. c3 Rd5+ 33. Nd4
      Bg4+ 34. Ke1 Re5+ 35. Kf1 Re1+ 36. Kf2 Re2+ 37. Kg1 Re1+ 38. Kf2 Rf1+ 39. Kxf1
      Bg2+ 40. Kg1 Bf1 41. Nf5+ Kd8 42. Nd6 Bf5 43. Nxf7+ Ke7 44. Nd6 Ke6 45. Bd7+
      Kxd7 46. Kh2 cxd6 47. Kh1 d5 48. Kh2 Be2 49. Kh1 Bf3+ 50. Kg1 Qc5+ 51. Kf1 Bh3+
      52. Ke1 Qf2+ 53. Kxf2 Kd6 54. Kg1 Ke6 55. f5+ Kxf5 56. Kh2 Kg5 57. Kg1 b5 58.
      Kf2 Nh6 59. Kg1 Be2 60. Kh1 Bf3+ 61. Kh2 Ng4+ 62. Kg1 Bfg2 63. c4 Kh6 64. cxd5
      Be4 65. d6 Nd7 1/2-1/2

      """),
]
