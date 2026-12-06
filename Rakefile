# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "lib" << "test"
  t.pattern = "test/**/*_test.rb"
  t.warning = false
end

desc "Зібрати каталог за налаштуваннями з config/settings.yml"
task :run do
  ruby "main.rb"
end

desc "Запустити відбір книжок за сценарієм Ruby DSL"
task :dsl do
  ruby "main.rb", "--dsl", "dsl/products_pipeline.rb"
end

desc "Видалити згенеровані бази, результати та журнали"
task :clean do
  rm_rf Dir["data/*", "output/*", "logs/*"].reject { |f| File.basename(f) == ".gitkeep" }
end

task default: :test
