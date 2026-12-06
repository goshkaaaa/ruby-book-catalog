# frozen_string_literal: true

pipeline "Історична проза до £35" do
  source "https://books.toscrape.com/catalogue/category/books/historical-fiction_4/index.html",
         timeout: 15, delay: 1, max_pages: 2, next_page: "li.next a"

  extract items: "article.product_pod" do
    field :name,         selector: "h3 a", attr: "title", required: true
    field :url,          selector: "h3 a", attr: "href"
    field :price,        selector: ".price_color", normalize: :price
    field :rating,       selector: "p.star-rating", attr: "class", normalize: :rating
    field :in_stock,     selector: ".availability", normalize: :stock
    field :image_url,    selector: ".image_container img", attr: "src"
    field :category,     selector: ".page-header h1", scope: :page
  end

  filter(:price) { |price| price && price.positive? && price <= 35 }
  filter(:rating) { |rating| rating && rating >= 3 }
  filter(:in_stock) { |in_stock| in_stock == true }

  save_to :sqlite, table: "historical_fiction_selection", path: "data/historical_fiction_selection.sqlite3"
  export :json, path: "output/historical_fiction_selection.json"
  export :csv,  path: "output/historical_fiction_selection.csv"

  download_images to: "output/historical_fiction_covers", threads: 4
  archive_to "output/historical_fiction_selection.zip"
end
