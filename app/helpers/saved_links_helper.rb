module SavedLinksHelper
  SHOWN = 3

  # Checked again where it becomes a link, whatever way the row got there.
  def web_address(link) = SavedLink.web?(link.url) ? link.url : "#"

  # What the bookmark runs on the page he is reading: it opens Stockerly with the address, the
  # title and what he selected, and nothing else.
  def bookmark_code(address)
    limits = SavedLink::LONGEST
    # Cut by whole characters: half an emoji makes encodeURIComponent throw.
    "javascript:(()=>{const c=(t,n)=>encodeURIComponent(Array.from(String(t)).slice(0,n).join(''));" \
      "window.open(#{address.to_json}+'?url='+encodeURIComponent(location.href)+'&title='+c(document.title,#{limits[:title]})+'&quote='+c(window.getSelection(),#{limits[:quote]}),'_blank','noopener')})()"
  end
end
