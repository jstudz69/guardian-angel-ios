import SwiftUI

struct FoodTileView: View {
    var name: String
    var brand: String? = nil
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let asset = FoodTiles.asset(name: name, brand: brand) {
                Image(asset)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Theme.fill)
                    .overlay {
                        Image(systemName: "fork.knife")
                            .font(.system(size: size * 0.34, weight: .medium))
                            .foregroundStyle(Theme.lime)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

enum FoodTiles {
    /// Longest specific phrase wins. A finished dish outranks an ingredient inside its name.
    static func asset(name: String, brand: String?) -> String? {
        let text = normalize("\(name) \(brand ?? "")")
        guard !text.isEmpty else { return nil }
        let tokens = Set(text.split(separator: " ").map(String.init))
        var best: (asset: String, score: Int)?
        for tile in catalog {
            for phrase in tile.phrases {
                let score = matchScore(phrase, rank: tile.rank, text: text, tokens: tokens)
                guard score > 0 else { continue }
                if score > (best?.score ?? 0) {
                    best = (tile.asset, score)
                }
            }
        }
        return best?.asset
    }

    private static func matchScore(_ phrase: String, rank: Int, text: String, tokens: Set<String>) -> Int {
        let parts = phrase.split(separator: " ").map(String.init)
        let matched: Bool
        if parts.count <= 1 {
            let word = parts.first ?? phrase
            if tokens.contains(word) {
                matched = true
            } else if word.count >= 5, tokens.contains(where: { $0.count > word.count && $0.hasSuffix(word) }) {
                matched = true
            } else {
                matched = false
            }
        } else {
            matched = text.contains(phrase)
        }
        guard matched else { return 0 }
        return phrase.count + (parts.count > 1 ? 14 : 0) + rank
    }

    private static func normalize(_ raw: String) -> String {
        let folded = raw.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        let spaced = folded.map { character -> Character in
            character.isLetter || character.isNumber ? character : " "
        }
        return String(spaced).split(separator: " ").joined(separator: " ")
    }

    private struct Tile {
        var asset: String
        var rank: Int = 0
        var phrases: [String]
    }

    private static let catalog: [Tile] = [
        Tile(asset: "food-oatmeal", rank: 24, phrases: [
            "oatmeal", "overnight oat", "overnight oats", "porridge", "oat bran", "steel cut", "oats"
        ]),
        Tile(asset: "food-eggs", phrases: [
            "fried egg", "sunny side", "boiled egg", "hard boiled", "soft boiled", "poached egg", "egg white", "eggs", "egg"
        ]),
        Tile(asset: "food-omelette", rank: 24, phrases: [
            "omelette", "omelet", "scrambled", "frittata", "quiche", "scramble"
        ]),
        Tile(asset: "food-bacon", phrases: ["bacon", "pancetta"]),
        Tile(asset: "food-sausage", phrases: [
            "sausage", "bratwurst", "kielbasa", "chorizo", "andouille", "breakfast link"
        ]),
        Tile(asset: "food-pancakes", rank: 48, phrases: ["pancake", "pancakes", "hotcake", "flapjack"]),
        Tile(asset: "food-waffle", rank: 48, phrases: ["waffle", "waffles"]),
        Tile(asset: "food-french-toast", rank: 48, phrases: ["french toast"]),
        Tile(asset: "food-yogurt", rank: 24, phrases: [
            "greek yogurt", "yogurt", "yoghurt", "skyr", "kefir", "chobani", "fage", "siggi"
        ]),
        Tile(asset: "food-cereal", rank: 24, phrases: [
            "cereal", "cheerios", "corn flake", "frosted flake", "granola cereal", "muesli"
        ]),
        Tile(asset: "food-granola", phrases: ["granola"]),
        Tile(asset: "food-toast", phrases: ["toast", "english muffin"]),
        Tile(asset: "food-bagel", rank: 48, phrases: ["bagel", "bagels"]),
        Tile(asset: "food-croissant", rank: 48, phrases: ["croissant", "pain au chocolat"]),
        Tile(asset: "food-muffin", rank: 48, phrases: ["muffin", "muffins"]),
        Tile(asset: "food-avocado", phrases: ["guacamole", "avocado"]),
        Tile(asset: "food-banana", phrases: ["banana", "plantain"]),
        Tile(asset: "food-apple", phrases: ["applesauce", "apple", "pear", "peach", "plum", "nectarine"]),
        Tile(asset: "food-berries", phrases: [
            "strawberry", "blueberry", "raspberry", "blackberry", "cranberry", "cherry", "berry", "berries", "kiwi"
        ]),
        Tile(asset: "food-orange", phrases: [
            "clementine", "tangerine", "mandarin", "grapefruit", "lemon", "lime", "orange", "citrus"
        ]),
        Tile(asset: "food-grapes", phrases: ["raisin", "grape", "grapes"]),
        Tile(asset: "food-watermelon", phrases: ["watermelon", "cantaloupe", "honeydew", "melon"]),
        Tile(asset: "food-mango", phrases: ["pineapple", "papaya", "mango"]),
        Tile(asset: "food-coffee", phrases: [
            "cold brew", "americano", "espresso", "coffee", "cortado"
        ]),
        Tile(asset: "food-latte", rank: 48, phrases: [
            "cappuccino", "macchiato", "flat white", "mocha", "latte"
        ]),
        Tile(asset: "food-tea", phrases: [
            "matcha", "chai", "kombucha", "herbal tea", "green tea", "black tea", "tea"
        ]),
        Tile(asset: "food-boba", rank: 48, phrases: ["bubble tea", "boba", "milk tea"]),
        Tile(asset: "food-smoothie", rank: 48, phrases: ["smoothie", "acai smoothie"]),
        Tile(asset: "food-acai", rank: 48, phrases: ["acai", "smoothie bowl"]),
        Tile(asset: "food-juice", phrases: ["juice", "lemonade", "nectar"]),
        Tile(asset: "food-soda", phrases: [
            "energy drink", "red bull", "monster", "gatorade", "powerade", "cola", "soda", "sprite", "pepsi", "coke", "fanta", "ginger ale"
        ]),
        Tile(asset: "food-water", phrases: ["sparkling water", "mineral water", "water", "seltzer"]),
        Tile(asset: "food-beer", phrases: ["beer", "lager", "ipa", "ale", "stout", "pilsner"]),
        Tile(asset: "food-wine", phrases: [
            "champagne", "prosecco", "cocktail", "margarita", "wine", "whiskey", "whisky", "vodka", "tequila"
        ]),
        Tile(asset: "food-milk", phrases: [
            "almond milk", "oat milk", "soy milk", "coconut milk", "rice milk", "buttermilk", "milk"
        ]),
        Tile(asset: "food-shake", rank: 48, phrases: [
            "protein shake", "whey", "mass gainer", "shake"
        ]),
        Tile(asset: "food-chicken", phrases: [
            "chicken breast", "grilled chicken", "rotisserie", "chicken thigh", "ground chicken", "turkey", "duck", "chicken"
        ]),
        Tile(asset: "food-wings", rank: 48, phrases: ["chicken wing", "buffalo wing", "wings", "wing"]),
        Tile(asset: "food-fried-chicken", rank: 48, phrases: [
            "fried chicken", "chicken nugget", "nugget", "chicken tender", "tender", "popcorn chicken"
        ]),
        Tile(asset: "food-steak", phrases: [
            "ribeye", "sirloin", "filet mignon", "brisket", "roast beef", "pork chop", "pulled pork", "lamb", "beef", "steak", "pork"
        ]),
        Tile(asset: "food-burger", rank: 48, phrases: [
            "cheeseburger", "hamburger", "burger", "whopper", "big mac"
        ]),
        Tile(asset: "food-salmon", phrases: ["salmon", "lox", "smoked salmon"]),
        Tile(asset: "food-shrimp", phrases: ["shrimp", "prawn", "crab", "lobster", "scallop", "calamari", "squid"]),
        Tile(asset: "food-sushi", rank: 48, phrases: ["sashimi", "nigiri", "maki", "sushi", "california roll"]),
        Tile(asset: "food-tofu", phrases: ["tempeh", "seitan", "tofu"]),
        Tile(asset: "food-beans", phrases: [
            "black bean", "kidney bean", "pinto", "lentil", "chickpea", "edamame", "beans", "bean"
        ]),
        Tile(asset: "food-rice", phrases: ["brown rice", "white rice", "jasmine rice", "risotto", "quinoa", "couscous", "rice"]),
        Tile(asset: "food-fried-rice", rank: 48, phrases: ["fried rice"]),
        Tile(asset: "food-pasta", rank: 24, phrases: [
            "spaghetti", "fettuccine", "penne", "lasagna", "lasagne", "ravioli", "gnocchi", "alfredo", "bolognese", "pasta", "noodle", "noodles", "pad thai", "lo mein", "chow mein"
        ]),
        Tile(asset: "food-ramen", rank: 48, phrases: ["ramen", "udon", "soba"]),
        Tile(asset: "food-pizza", rank: 48, phrases: ["pizza", "calzone"]),
        Tile(asset: "food-sandwich", rank: 24, phrases: [
            "sandwich", "panini", "hoagie", "submarine", "grilled cheese", "blt", "gyro", "kebab", "shawarma", "banh mi", "pork bun"
        ]),
        Tile(asset: "food-burrito", rank: 24, phrases: [
            "burrito", "enchilada", "chipotle", "wrap"
        ]),
        Tile(asset: "food-taco", rank: 24, phrases: ["quesadilla", "taco", "tacos"]),
        Tile(asset: "food-salad", rank: 24, phrases: [
            "caesar", "cobb salad", "garden salad", "kale", "spinach", "lettuce", "arugula", "salad"
        ]),
        Tile(asset: "food-soup", rank: 24, phrases: [
            "chowder", "bisque", "broth", "noodle soup", "chicken noodle", "stew", "soup"
        ]),
        Tile(asset: "food-curry", rank: 24, phrases: [
            "butter chicken", "tikka", "masala", "korma", "vindaloo", "curry", "dal"
        ]),
        Tile(asset: "food-stirfry", rank: 24, phrases: ["stir fry", "stirfry", "pad see ew"]),
        Tile(asset: "food-fries", rank: 48, phrases: [
            "french fry", "french fries", "sweet potato fry", "waffle fry", "fries"
        ]),
        Tile(asset: "food-hotdog", rank: 48, phrases: ["hot dog", "hotdog", "corn dog"]),
        Tile(asset: "food-dumpling", rank: 48, phrases: [
            "potsticker", "gyoza", "wonton", "spring roll", "egg roll", "dumpling", "dumplings", "shumai"
        ]),
        Tile(asset: "food-pho", rank: 48, phrases: ["pho"]),
        Tile(asset: "food-poke", rank: 48, phrases: ["poke", "ahi"]),
        Tile(asset: "food-mac", rank: 48, phrases: [
            "mac and cheese", "macaroni and cheese", "macaroni", "mac cheese"
        ]),
        Tile(asset: "food-potato", phrases: ["baked potato", "mashed potato", "potato"]),
        Tile(asset: "food-sweet-potato", phrases: ["sweet potato", "yam"]),
        Tile(asset: "food-broccoli", phrases: [
            "broccoli", "cauliflower", "asparagus", "zucchini", "brussels", "cabbage", "vegetable"
        ]),
        Tile(asset: "food-cheese", phrases: [
            "mozzarella", "cheddar", "parmesan", "cottage cheese", "cream cheese", "cheese"
        ]),
        Tile(asset: "food-ice-cream", rank: 48, phrases: [
            "ice cream", "gelato", "sorbet", "milkshake", "haagen", "ben and jerry"
        ]),
        Tile(asset: "food-chocolate", phrases: ["dark chocolate", "chocolate"]),
        Tile(asset: "food-cookie", rank: 48, phrases: [
            "chocolate chip", "cookie", "cookies", "oreo", "biscoff", "biscuit"
        ]),
        Tile(asset: "food-cake", rank: 48, phrases: [
            "cheesecake", "brownie", "cupcake", "brownie", "cake", "pie"
        ]),
        Tile(asset: "food-donut", rank: 48, phrases: ["doughnut", "donut", "donuts"]),
        Tile(asset: "food-chips", phrases: [
            "potato chip", "tortilla chip", "doritos", "pringles", "cheetos", "lays", "nachos", "chips", "chip", "crisps"
        ]),
        Tile(asset: "food-nuts", phrases: [
            "almond", "walnut", "cashew", "pecan", "pistachio", "macadamia", "hazelnut", "peanut", "trail mix", "nuts", "nut"
        ]),
        Tile(asset: "food-popcorn", phrases: ["popcorn"]),
        Tile(asset: "food-peanut-butter", phrases: [
            "peanut butter", "almond butter", "nutella", "jam", "jelly", "honey"
        ]),
        Tile(asset: "food-bar", rank: 48, phrases: [
            "protein bar", "granola bar", "kind bar", "clif bar", "rxbar", "lara bar", "energy bar", "cliff bar", "quest bar"
        ]),
        Tile(asset: "food-bread", phrases: [
            "sourdough", "baguette", "ciabatta", "naan", "pita", "tortilla", "bread", "roll"
        ]),
        Tile(asset: "food-hummus", rank: 48, phrases: ["hummus", "falafel"]),
        Tile(asset: "food-chili", rank: 48, phrases: ["chili", "chilli"]),
        Tile(asset: "food-meatballs", rank: 48, phrases: ["meatball", "meatballs"]),
        Tile(asset: "food-fish", phrases: [
            "tilapia", "halibut", "mahi", "cod", "catfish", "shellfish", "sardine", "anchovy", "tuna", "fish", "seafood"
        ])
    ]
}
