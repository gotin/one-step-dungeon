// 絵（sprites.json）を読み、パレット番号の格子から SKTexture を作る。
// 書き出しの形は outputs/blade-of-lumia/scripts/export-ios-assets.mjs を参照。
//   palettes … 名前 → 色の配列（"#rrggbb"・"rgba(r,g,b,a)"・"transparent"・null＝使わない色）
//   sprites  … 名前 → { w, h, frames }（フレームは番号を 0-9a-z の1文字ずつ並べた文字列）

import SpriteKit

struct SpriteFile: Decodable {
	struct Sprite: Decodable {
		let w: Int
		let h: Int
		let frames: [String]
	}
	let palettes: [String: [String?]]
	let sprites: [String: Sprite]
}

/// 色 1 つ＝RGBA の 4 バイト（乗算済みアルファ＝CGImage の premultipliedLast に合わせる）
struct RGBA {
	var r: UInt8, g: UInt8, b: UInt8, a: UInt8
	static let clear = RGBA(r: 0, g: 0, b: 0, a: 0)

	static func parse(_ s: String?) -> RGBA {
		guard let s, s != "transparent" else { return .clear }
		if s.hasPrefix("#"), s.count == 7, let v = UInt32(s.dropFirst(), radix: 16) {
			return RGBA(r: UInt8(v >> 16 & 0xff), g: UInt8(v >> 8 & 0xff), b: UInt8(v & 0xff), a: 255)
		}
		if s.hasPrefix("rgba(") {
			let nums = s.dropFirst(5).dropLast().split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
			if nums.count == 4 {
				let a = nums[3]
				return RGBA(r: UInt8(nums[0] * a), g: UInt8(nums[1] * a), b: UInt8(nums[2] * a), a: UInt8(a * 255))
			}
		}
		return .clear
	}
}

final class SpriteAtlas {
	private let file: SpriteFile
	private var cache: [String: SKTexture] = [:]
	private static let digits: [Character: Int] = {
		var m: [Character: Int] = [:]
		for (i, ch) in "0123456789abcdefghijklmnopqrstuvwxyz".enumerated() { m[ch] = i }
		return m
	}()

	init(bundle: Bundle = .main) throws {
		guard let url = bundle.url(forResource: "sprites", withExtension: "json") else {
			throw NSError(domain: "SpriteAtlas", code: 1, userInfo: [NSLocalizedDescriptionKey: "sprites.json が無い（書き出しを回したか）"])
		}
		file = try JSONDecoder().decode(SpriteFile.self, from: Data(contentsOf: url))
	}

	func frameCount(_ sprite: String) -> Int? { file.sprites[sprite]?.frames.count }

	func size(_ sprite: String) -> CGSize? {
		guard let s = file.sprites[sprite] else { return nil }
		return CGSize(width: s.w, height: s.h)
	}

	/// 絵＋パレット＋フレーム番号のテクスチャ（拡大は最近傍＝ドットをぼかさない）
	func texture(_ sprite: String, palette: String, frame: Int = 0, flipX: Bool = false) -> SKTexture? {
		let key = "\(sprite)|\(palette)|\(frame)|\(flipX)"
		if let t = cache[key] { return t }
		guard let s = file.sprites[sprite], let pal = file.palettes[palette] else { return nil }
		let colors = pal.map(RGBA.parse)
		let str = Array(s.frames[frame % s.frames.count])
		var bytes = [UInt8](repeating: 0, count: s.w * s.h * 4)
		for y in 0..<s.h {
			for x in 0..<s.w {
				let idx = SpriteAtlas.digits[str[y * s.w + x]] ?? 0
				let c = idx < colors.count ? colors[idx] : .clear
				let dx = flipX ? s.w - 1 - x : x
				let o = (y * s.w + dx) * 4
				bytes[o] = c.r; bytes[o + 1] = c.g; bytes[o + 2] = c.b; bytes[o + 3] = c.a
			}
		}
		guard let t = SKTexture.pixels(bytes, width: s.w, height: s.h) else { return nil }
		cache[key] = t
		return t
	}
}

extension SKTexture {
	/// RGBA（乗算済みアルファ）の並びから作る。上の行から順・拡大は最近傍
	static func pixels(_ bytes: [UInt8], width: Int, height: Int) -> SKTexture? {
		guard let provider = CGDataProvider(data: Data(bytes) as CFData),
			  let img = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
								space: CGColorSpaceCreateDeviceRGB(),
								bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
								provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
		else { return nil }
		let t = SKTexture(cgImage: img)
		t.filteringMode = .nearest
		return t
	}
}
