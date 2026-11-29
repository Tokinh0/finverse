FROM ruby:3.2.11-bookworm

# Install dependencies. tesseract-ocr (+ Portuguese) and ghostscript read statements that are
# only images (Caixa internet banking PDFs); see Parsers::Ocr.
RUN apt-get update -qq && apt-get install -y \
  build-essential libpq-dev nodejs yarn tesseract-ocr tesseract-ocr-por ghostscript

# Set app directory
WORKDIR /app

# Set up bundler
COPY Gemfile Gemfile.lock ./
RUN bundle install

# Copy app files
COPY . .

# Precompile assets & prepare db
CMD ["bash", "-c", "rm -f tmp/pids/server.pid && bundle exec rails db:prepare && bundle exec rails s -b 0.0.0.0"]
