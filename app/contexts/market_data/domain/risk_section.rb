module MarketData
  module Domain
    # The part of a report titled "Item 1A. Risk Factors", as plain text. The title also appears
    # in the index and in cross references, so the longest stretch that starts with it is the one. Many print
    # it again at the top of every page, which does not end it.
    module RiskSection
      STARTS = /^\s*item\s*1a\b/i
      ENDS = /^\s*item\s*(?!1a\b)\d{1,2}[a-c]?\b/i
      LONGEST = 120_000
      BLOCKS = "p, div, tr, li, h1, h2, h3, h4, h5, h6, br".freeze

      def self.call(html)
        lines = text_of(html).lines
        starts = lines.each_index.select { |index| lines[index].match?(STARTS) }
        stretches = starts.map do |from|
          to = ((from + 1)...lines.size).find { |index| lines[index].match?(ENDS) } || lines.size
          lines[from...to].join
        end
        stretches.max_by(&:size).to_s.squeeze("\n").strip.first(LONGEST)
      end

      # A line of the source is not a line of the page: only a block starts one.
      def self.text_of(html)
        page = Nokogiri::HTML(html.dup.force_encoding("UTF-8").scrub(" "), nil, "UTF-8")
        page.css("script, style, head").remove
        page.xpath("//text()[not(ancestor::pre)]").each { |node| node.content = node.content.gsub(/[ \t\r\n]+/, " ") }
        page.css(BLOCKS).each do |node|
          node.before("\n")
          node.after("\n")
        end
        page.text.tr("\u00a0", " ").gsub(/[ \t]+/, " ").gsub(/ ?\n[ \n]*/, "\n")
      end
      private_class_method :text_of
    end
  end
end
