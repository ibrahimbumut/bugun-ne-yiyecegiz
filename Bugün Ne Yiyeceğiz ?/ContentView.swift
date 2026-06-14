import SwiftUI
import CoreLocation
import Observation

// MARK: - Models
struct Place: Identifiable {
    let id = UUID()
    let name: String
    let rating: Double
    let isOpen: Bool
    let address: String
    let priceLevel: String
}

struct SpoonacularRecipe: Codable {
    let id: Int
    let title: String
    let usedIngredientCount: Int
    let missedIngredientCount: Int
}

struct SpoonacularRecipeDetail: Codable {
    let id: Int
    let title: String
    let readyInMinutes: Int
    let servings: Int
    let summary: String
    let extendedIngredients: [Ingredient]
    let analyzedInstructions: [InstructionGroup]
    let nutrition: Nutrition?
    
    struct Ingredient: Codable, Identifiable {
        let id: Int
        let name: String
        let amount: Double
        let unit: String
    }
    
    struct InstructionGroup: Codable {
        let steps: [Step]
        struct Step: Codable, Identifiable {
            let number: Int
            let step: String
            var id: Int { number }
        }
    }
    
    struct Nutrition: Codable {
        let nutrients: [Nutrient]
        struct Nutrient: Codable {
            let name: String
            let amount: Double
            let unit: String
        }
    }
}

struct Recipe: Identifiable {
    let id: Int
    let name: String
    let usedCount: Int
    let missedCount: Int
}

// MARK: - Location Manager
@Observable
class LocationManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var location: CLLocation?
    
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        location = locations.last
    }
}

// MARK: - Places Service
@Observable
class PlacesService {
    var places: [Place] = []
    var isLoading = false
    var errorMessage: String? = nil
    
    private let apiKey = "AIzaSyD_-mRSrZWpY94AnbqhgknfdHfHvxNYZqQ"
    
    func searchPlaces(query: String, lat: Double, lng: Double) {
        isLoading = true
        places = []
        errorMessage = nil
        
        guard let url = URL(string: "https://places.googleapis.com/v1/places:searchText") else { return }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue("places.displayName,places.rating,places.currentOpeningHours,places.formattedAddress,places.priceLevel", forHTTPHeaderField: "X-Goog-FieldMask")
        
        let body: [String: Any] = [
            "textQuery": query,
            "locationBias": [
                "circle": [
                    "center": ["latitude": lat, "longitude": lng],
                    "radius": 2000.0
                ]
            ],
            "maxResultCount": 10,
            "languageCode": "tr"
        ]
        
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                self?.isLoading = false
                if let error = error { self?.errorMessage = error.localizedDescription; return }
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let arr = json["places"] as? [[String: Any]] else {
                    self?.errorMessage = "Sonuç bulunamadı"; return
                }
                self?.places = arr.compactMap { p in
                    let name = (p["displayName"] as? [String: Any])?["text"] as? String ?? "?"
                    let rating = p["rating"] as? Double ?? 0
                    let address = p["formattedAddress"] as? String ?? ""
                    let isOpen = (p["currentOpeningHours"] as? [String: Any])?["openNow"] as? Bool ?? false
                    let price = p["priceLevel"] as? String ?? ""
                    let priceSymbol = ["PRICE_LEVEL_INEXPENSIVE": "₺", "PRICE_LEVEL_MODERATE": "₺₺", "PRICE_LEVEL_EXPENSIVE": "₺₺₺"][price] ?? ""
                    return Place(name: name, rating: rating, isOpen: isOpen, address: address, priceLevel: priceSymbol)
                }
            }
        }.resume()
    }
}

// MARK: - Recipes Service
@Observable
class RecipesService {
    var recipes: [Recipe] = []
    var isLoading = false
    var errorMessage: String? = nil
    
    private let spoonacularKey = "d09cc80a0be24987bad3c7a4179d30c1"
    
    let translations: [String: String] = [
        "Yumurta": "egg", "Domates": "tomato", "Soğan": "onion",
        "Peynir": "cheese", "Patates": "potato", "Tavuk": "chicken",
        "Makarna": "pasta", "Pirinç": "rice", "Süt": "milk",
        "Tereyağı": "butter", "Un": "flour", "Sarımsak": "garlic",
        "Biber": "pepper", "Tuz": "salt", "Zeytinyağı": "olive oil",
        "Mercimek": "lentil", "Nohut": "chickpea", "Kıyma": "ground beef",
        "Patlıcan": "eggplant", "Kabak": "zucchini", "Ispanak": "spinach"
    ]
    
    func searchRecipes(ingredients: [String]) {
        guard !ingredients.isEmpty else { return }
        isLoading = true
        recipes = []
        errorMessage = nil
        
        let englishIngredients = ingredients.map { translations[$0] ?? $0 }
        let query = englishIngredients.joined(separator: ",+")
        let urlString = "https://api.spoonacular.com/recipes/findByIngredients?ingredients=\(query)&number=10&ranking=1&apiKey=\(spoonacularKey)"
        
        guard let encoded = urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: encoded) else { return }
        
        URLSession.shared.dataTask(with: url) { [weak self] data, _, error in
            DispatchQueue.main.async {
                self?.isLoading = false
                if let error = error { self?.errorMessage = error.localizedDescription; return }
                guard let data = data,
                      let arr = try? JSONDecoder().decode([SpoonacularRecipe].self, from: data) else {
                    self?.errorMessage = "Tarif bulunamadı"; return
                }
                self?.recipes = arr.map { r in
                    Recipe(id: r.id, name: r.title, usedCount: r.usedIngredientCount, missedCount: r.missedIngredientCount)
                }
            }
        }.resume()
    }
    
    func fetchDetail(id: Int, completion: @escaping (SpoonacularRecipeDetail?) -> Void) {
        let urlString = "https://api.spoonacular.com/recipes/\(id)/information?includeNutrition=true&apiKey=\(spoonacularKey)"
        guard let url = URL(string: urlString) else { completion(nil); return }
        
        URLSession.shared.dataTask(with: url) { data, _, _ in
            DispatchQueue.main.async {
                guard let data = data,
                      let detail = try? JSONDecoder().decode(SpoonacularRecipeDetail.self, from: data) else {
                    completion(nil); return
                }
                completion(detail)
            }
        }.resume()
    }
}

// MARK: - Content View
struct ContentView: View {
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Ana Sayfa", systemImage: "house.fill") }
            PlacesView()
                .tabItem { Label("Mekanlar", systemImage: "map.fill") }
            RecipesView()
                .tabItem { Label("Tarifler", systemImage: "fork.knife") }
            ProfileView()
                .tabItem { Label("Profil", systemImage: "person.fill") }
        }
        .accentColor(Color(red: 1.0, green: 0.42, blue: 0.21))
    }
}

// MARK: - Home View
struct HomeView: View {
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Merhaba 👋")
                            .font(.title2).fontWeight(.semibold)
                        Text("Bugün ne yiyeceğiz?")
                            .font(.largeTitle).fontWeight(.bold)
                            .foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.21))
                    }
                    .padding(.horizontal)
                    
                    Text("Ne canın çekiyor?")
                        .font(.headline).padding(.horizontal)
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(["🍕 Pizza", "🌯 Döner", "🍜 Çorba", "🥗 Salata", "🍔 Burger", "🥙 Lahmacun"], id: \.self) { item in
                                Text(item)
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .background(Color(red: 1.0, green: 0.42, blue: 0.21).opacity(0.1))
                                    .cornerRadius(20).font(.subheadline)
                            }
                        }
                        .padding(.horizontal)
                    }
                    
                    Text("Yakın Mekanlar")
                        .font(.headline).padding(.horizontal)
                    
                    VStack(spacing: 12) {
                        PlaceCardView(name: "Çiya Sofrası", rating: 4.8, isOpen: true, address: "Kadıköy", priceLevel: "₺₺")
                        PlaceCardView(name: "Kadıköy Balık Ekmek", rating: 4.5, isOpen: true, address: "Kadıköy", priceLevel: "₺")
                    }
                    .padding(.horizontal)
                    
                    Text("Evde Pişir")
                        .font(.headline).padding(.horizontal)
                    
                    VStack(spacing: 12) {
                        RecipeCardView(name: "Menemen", time: "15 dk", calories: 320, emoji: "🍳", difficulty: "Kolay")
                        RecipeCardView(name: "Mercimek Çorbası", time: "25 dk", calories: 210, emoji: "🥘", difficulty: "Kolay")
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationBarHidden(true)
        }
    }
}

// MARK: - Places View
struct PlacesView: View {
    @State private var locationManager = LocationManager()
    @State private var placesService = PlacesService()
    @State private var searchText = ""
    @State private var selectedCategory = ""
    
    let categories = ["Restoran", "Pizza", "Döner", "Çorba", "Burger", "Kahvaltı", "Tatlı", "Kahve"]
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                    TextField("Ne yemek istiyorsun?", text: $searchText)
                        .onSubmit { search() }
                    if !searchText.isEmpty {
                        Button(action: { searchText = ""; placesService.places = [] }) {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }
                    }
                }
                .padding(12)
                .background(Color(.systemGray6))
                .cornerRadius(12)
                .padding(.horizontal)
                .padding(.top, 8)
                
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(categories, id: \.self) { category in
                            Button(action: {
                                selectedCategory = category
                                searchText = category
                                search()
                            }) {
                                Text(category)
                                    .font(.subheadline)
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(selectedCategory == category ?
                                        Color(red: 1.0, green: 0.42, blue: 0.21) : Color(.systemGray6))
                                    .foregroundColor(selectedCategory == category ? .white : .primary)
                                    .cornerRadius(20)
                            }
                        }
                    }
                    .padding(.horizontal).padding(.vertical, 10)
                }
                
                if placesService.isLoading {
                    Spacer()
                    ProgressView("Mekanlar aranıyor...")
                    Spacer()
                } else if let error = placesService.errorMessage {
                    Spacer()
                    Text(error).foregroundColor(.red).padding()
                    Spacer()
                } else if placesService.places.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Text("🗺").font(.system(size: 50))
                        Text("Kategori seç veya ara").foregroundColor(.secondary)
                    }
                    Spacer()
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(placesService.places) { place in
                                PlaceCardView(name: place.name, rating: place.rating, isOpen: place.isOpen, address: place.address, priceLevel: place.priceLevel)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Mekanlar")
        }
    }
    
    func search() {
        let lat = locationManager.location?.coordinate.latitude ?? 41.0082
        let lng = locationManager.location?.coordinate.longitude ?? 28.9784
        placesService.searchPlaces(query: searchText.isEmpty ? selectedCategory : searchText, lat: lat, lng: lng)
    }
}

// MARK: - Recipes View
struct RecipesView: View {
    @State private var recipesService = RecipesService()
    @State private var ingredients: [String] = []
    @State private var newIngredient = ""
    @State private var selectedRecipe: Recipe? = nil
    @State private var recipeDetail: SpoonacularRecipeDetail? = nil
    @State private var showDetail = false
    @State private var loadingDetail = false
    
    let suggestions = ["Yumurta", "Domates", "Soğan", "Peynir", "Patates", "Tavuk", "Makarna", "Pirinç", "Süt", "Tereyağı"]
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Evdeki malzemeler")
                            .font(.headline)
                        
                        HStack {
                            TextField("Malzeme ekle...", text: $newIngredient)
                                .padding(10)
                                .background(Color(.systemGray6))
                                .cornerRadius(10)
                            Button(action: addIngredient) {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 32))
                                    .foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.21))
                            }
                        }
                        
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(suggestions, id: \.self) { s in
                                    Button(action: {
                                        if !ingredients.contains(s) { ingredients.append(s) }
                                    }) {
                                        Text(s)
                                            .font(.caption)
                                            .padding(.horizontal, 12).padding(.vertical, 6)
                                            .background(ingredients.contains(s) ?
                                                Color(red: 1.0, green: 0.42, blue: 0.21) : Color(.systemGray6))
                                            .foregroundColor(ingredients.contains(s) ? .white : .primary)
                                            .cornerRadius(20)
                                    }
                                }
                            }
                        }
                        
                        if !ingredients.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], alignment: .leading, spacing: 8) {
                                ForEach(ingredients, id: \.self) { item in
                                    HStack(spacing: 4) {
                                        Text(item).font(.caption)
                                        Button(action: { ingredients.removeAll { $0 == item } }) {
                                            Image(systemName: "xmark").font(.system(size: 10))
                                        }
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Color(red: 1.0, green: 0.42, blue: 0.21).opacity(0.15))
                                    .foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.21))
                                    .cornerRadius(20)
                                }
                            }
                            
                            Button(action: { recipesService.searchRecipes(ingredients: ingredients) }) {
                                HStack {
                                    Image(systemName: "sparkles")
                                    Text("Tarif Öner")
                                }
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color(red: 1.0, green: 0.42, blue: 0.21))
                                .foregroundColor(.white)
                                .cornerRadius(14)
                            }
                        }
                    }
                    .padding(.horizontal)
                    
                    if recipesService.isLoading {
                        HStack { Spacer(); ProgressView("Tarifler aranıyor..."); Spacer() }
                    } else if let error = recipesService.errorMessage {
                        Text(error).foregroundColor(.red).padding(.horizontal)
                    } else if !recipesService.recipes.isEmpty {
                        Text("Önerilen tarifler")
                            .font(.headline).padding(.horizontal)
                        
                        VStack(spacing: 12) {
                            ForEach(recipesService.recipes) { recipe in
                                Button(action: { openDetail(recipe: recipe) }) {
                                    HStack(spacing: 14) {
                                        Text("🍳")
                                            .font(.system(size: 36))
                                            .frame(width: 60, height: 60)
                                            .background(Color.orange.opacity(0.1))
                                            .cornerRadius(12)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(recipe.name)
                                                .font(.subheadline).fontWeight(.semibold)
                                                .lineLimit(2)
                                                .foregroundColor(.primary)
                                            HStack(spacing: 8) {
                                                Text("✅ \(recipe.usedCount) eşleşti")
                                                    .font(.caption).foregroundColor(.green)
                                                if recipe.missedCount > 0 {
                                                    Text("➕ \(recipe.missedCount) eksik")
                                                        .font(.caption).foregroundColor(.secondary)
                                                }
                                                Text("Detay →")
                                                    .font(.caption)
                                                    .foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.21))
                                            }
                                        }
                                        Spacer()
                                    }
                                    .padding()
                                    .background(Color(.systemBackground))
                                    .cornerRadius(16)
                                    .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 2)
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Tarifler")
            .sheet(isPresented: $showDetail) {
                if loadingDetail {
                    VStack {
                        ProgressView("Tarif yükleniyor...")
                    }
                } else if let detail = recipeDetail {
                    RecipeDetailView(detail: detail)
                }
            }
        }
    }
    
    func addIngredient() {
        let trimmed = newIngredient.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && !ingredients.contains(trimmed) {
            ingredients.append(trimmed)
            newIngredient = ""
        }
    }
    
    func openDetail(recipe: Recipe) {
        loadingDetail = true
        showDetail = true
        recipeDetail = nil
        recipesService.fetchDetail(id: recipe.id) { detail in
            recipeDetail = detail
            loadingDetail = false
        }
    }
}

// MARK: - Recipe Detail View
struct RecipeDetailView: View {
    let detail: SpoonacularRecipeDetail
    @Environment(\.dismiss) var dismiss
    
    var calories: String {
        let cal = detail.nutrition?.nutrients.first { $0.name == "Calories" }
        if let cal = cal { return "\(Int(cal.amount)) kcal" }
        return "-"
    }
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    
                    // Özet bilgiler
                    HStack(spacing: 0) {
                        InfoBox(icon: "⏱", label: "Süre", value: "\(detail.readyInMinutes) dk")
                        Divider()
                        InfoBox(icon: "👤", label: "Porsiyon", value: "\(detail.servings) kişi")
                        Divider()
                        InfoBox(icon: "🔥", label: "Kalori", value: calories)
                    }
                    .frame(height: 70)
                    .background(Color(.systemGray6))
                    .cornerRadius(14)
                    .padding(.horizontal)
                    
                    // Malzemeler
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Malzemeler")
                            .font(.headline).padding(.horizontal)
                        ForEach(detail.extendedIngredients) { ing in
                            HStack {
                                Text("•").foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.21))
                                Text("\(String(format: "%.0f", ing.amount)) \(ing.unit) \(ing.name)")
                                    .font(.subheadline)
                            }
                            .padding(.horizontal)
                        }
                    }
                    
                    // Yapılış
                    if let steps = detail.analyzedInstructions.first?.steps, !steps.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Yapılış")
                                .font(.headline).padding(.horizontal)
                            ForEach(steps) { step in
                                HStack(alignment: .top, spacing: 12) {
                                    Text("\(step.number)")
                                        .font(.caption).fontWeight(.bold)
                                        .foregroundColor(.white)
                                        .frame(width: 24, height: 24)
                                        .background(Color(red: 1.0, green: 0.42, blue: 0.21))
                                        .clipShape(Circle())
                                    Text(step.step)
                                        .font(.subheadline)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle(detail.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Kapat") { dismiss() }
                }
            }
        }
    }
}

struct InfoBox: View {
    let icon: String
    let label: String
    let value: String
    
    var body: some View {
        VStack(spacing: 4) {
            Text(icon).font(.title3)
            Text(value).font(.subheadline).fontWeight(.semibold)
            Text(label).font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Profile View
struct ProfileView: View {
    var body: some View {
        NavigationView {
            VStack {
                Text("Profil sayfası yakında geliyor...")
                    .foregroundColor(.secondary)
            }
            .navigationTitle("Profil")
        }
    }
}

// MARK: - Place Card
struct PlaceCardView: View {
    let name: String
    let rating: Double
    let isOpen: Bool
    let address: String
    let priceLevel: String
    
    var body: some View {
        HStack(spacing: 14) {
            Text("🍽")
                .font(.system(size: 36))
                .frame(width: 60, height: 60)
                .background(Color(red: 1.0, green: 0.42, blue: 0.21).opacity(0.1))
                .cornerRadius(12)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.subheadline).fontWeight(.semibold)
                Text(address).font(.caption).foregroundColor(.secondary).lineLimit(1)
                HStack(spacing: 8) {
                    if rating > 0 {
                        Text("⭐ \(rating, specifier: "%.1f")").font(.caption).foregroundColor(.secondary)
                    }
                    if !priceLevel.isEmpty {
                        Text(priceLevel).font(.caption).foregroundColor(.secondary)
                    }
                    Text(isOpen ? "Açık" : "Kapalı")
                        .font(.caption).fontWeight(.medium)
                        .foregroundColor(isOpen ? .green : .red)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(isOpen ? Color.green.opacity(0.1) : Color.red.opacity(0.1))
                        .cornerRadius(8)
                }
            }
            Spacer()
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 2)
    }
}

// MARK: - Recipe Card
struct RecipeCardView: View {
    let name: String
    let time: String
    let calories: Int
    let emoji: String
    let difficulty: String
    
    var body: some View {
        HStack(spacing: 14) {
            Text(emoji)
                .font(.system(size: 36))
                .frame(width: 60, height: 60)
                .background(Color.orange.opacity(0.1))
                .cornerRadius(12)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.subheadline).fontWeight(.semibold)
                HStack(spacing: 8) {
                    Text("⏱ \(time)").font(.caption).foregroundColor(.secondary)
                    Text("🔥 \(calories) kal").font(.caption).foregroundColor(.secondary)
                    Text(difficulty)
                        .font(.caption).fontWeight(.medium).foregroundColor(.orange)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.1)).cornerRadius(8)
                }
            }
            Spacer()
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(16)
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 2)
    }
}

#Preview {
    ContentView()
}
